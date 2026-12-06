"""Registre d'une réplique : la partie disponible (AP) de TontiNet.

N'importe quelle réplique accepte une cotisation ou une fiche de membre, sans
se coordonner avec les autres (RG2) ; les CRDT convergent ensuite par
anti-entropie (RG4) : G-Set pour les cotisations, registres multi-valeurs à
versions vectorielles pour les fiches des membres.
Les données critiques (tontines, ordre, versements) viennent de la machine à
états Raft, qu'on ne fait ici que lire.
"""
from __future__ import annotations

from . import horloge
from .crdt import GSet, RegistresMV
from .machine import CREEE, LANCEE, VERSE, MachineEtats
from .modeles import Adhesion, Cotisation, Engagement, ErreurMetier, Signalement

AUTEUR_PAR_DEFAUT = "organisatrice"


class Registre:
    def __init__(self, machine: MachineEtats, stockage=None):
        self.machine = machine
        self.stockage = stockage
        self.cotisations: GSet[Cotisation] = GSet(stockage.charger_elements("cotisation") if stockage else [])
        self.adhesions: RegistresMV[Adhesion] = RegistresMV(stockage.charger_adhesions() if stockage else [])
        self.signalements: GSet[Signalement] = GSet(stockage.charger_elements("signalement") if stockage else [])
        self.engagements: GSet[Engagement] = GSet(stockage.charger_elements("engagement") if stockage else [])

    def _sauver(self, table, elements):
        if self.stockage and elements:
            self.stockage.sauver_elements(table, elements)

    def _sauver_membres(self, cles):
        if self.stockage:
            for cle in cles:
                self.stockage.remplacer_adhesions(cle, self.adhesions.versions(cle))

    # ------------------------------------------------------------ écritures
    def ecrire_membre(self, tontine: str, membre: str, nom: str, telephone: str | None = None,
                      collecteur: str = "", auteur: str = "", contexte=None,
                      prenom: str = "", age: int = 0, npi: str | None = None,
                      quartier: str = "", profession: str = "") -> str:
        """Inscrit un membre, ou modifie sa fiche. Renvoie "nouvelle", "doublon" ou "obsolete".

        `contexte` est la version vectorielle de la fiche telle que l'auteur l'a
        lue (vide pour une première saisie). La nouvelle version est
        contexte + 1 sur la composante de l'auteur. Elle est calculée de façon
        déterministe à partir de la requête : une requête réémise (même à une
        autre réplique) produit exactement la même version, c'est un doublon (RG3).

        Une modification faite sans avoir vu une autre (deux collecteurs hors
        connexion) est CONCURRENTE : les deux versions sont gardées, et la fiche
        est signalée en conflit au lieu de perdre l'une des deux saisies.

        `telephone` absent : on garde le numéro actuel. Les lectures ne montrent
        qu'un numéro masqué (RG7) ; le collecteur peut donc corriger le nom ou
        l'âge sans connaître le numéro complet.
        """
        t = self.machine.tontine(tontine)
        auteur = auteur or collecteur or AUTEUR_PAR_DEFAUT
        version = horloge.incrementer(horloge.normaliser(contexte), auteur)
        if not telephone:
            numeros = {v.telephone for v in self.adhesions.versions(f"{tontine}/{membre}")}
            if not numeros:
                raise ErreurMetier(422, "numéro de téléphone obligatoire pour une inscription")
            if len(numeros) > 1:
                raise ErreurMetier(409, "fiche en conflit sur le numéro : préciser le numéro")
            telephone = numeros.pop()
        if npi is None:
            # Comme le numéro : le NPI n'est lu que masqué, absent = inchangé.
            valeurs = {v.npi for v in self.adhesions.versions(f"{tontine}/{membre}")}
            if len(valeurs) > 1:
                raise ErreurMetier(409, "fiche en conflit sur le NPI : préciser le NPI")
            npi = valeurs.pop() if valeurs else ""
        a = Adhesion(tontine=tontine, membre=membre, nom=nom, telephone=telephone,
                     collecteur=collecteur, auteur=auteur, version=version, prenom=prenom, age=age,
                     npi=npi, quartier=quartier, profession=profession)
        if a.cle not in self.adhesions:
            # Nouveau membre : seulement avant le lancement, et dans la limite des places.
            if t["phase"] != CREEE:
                raise ErreurMetier(409, "tontine déjà lancée : inscription refusée")
            if len(self.membres(tontine)) >= t["nb_membres"]:
                raise ErreurMetier(409, f"tontine complète ({t['nb_membres']} membres)")
        statut = self.adhesions.integrer(a)
        if statut == "nouvelle":
            self._sauver_membres([a.cle])
        return statut

    def signaler(self, s: Signalement) -> bool:
        """Enregistre un signalement pour l'organisatrice. Renvoie True si doublon."""
        self.machine.tontine(s.tontine)  # 404 si la tontine est inconnue
        if not s.message.strip():
            raise ErreurMetier(422, "le message est vide")
        existant = self.signalements.get(s.id)
        if existant is not None:
            if existant.meme_contenu(s):
                return True
            raise ErreurMetier(409, f"l'identifiant {s.id} existe déjà avec un autre contenu")
        self.signalements.ajouter(s)
        self._sauver("signalement", [s])
        return False

    def engager(self, e: Engagement) -> bool:
        """Enregistre le règlement signé par un membre. Renvoie True si doublon."""
        self.machine.tontine(e.tontine)
        if not e.signature_png or not e.reglement_empreinte:
            raise ErreurMetier(422, "signature ou règlement manquant")
        existant = self.engagements.get(e.id)
        if existant is not None:
            if existant.meme_contenu(e):
                return True
            raise ErreurMetier(409, f"l'identifiant {e.id} existe déjà avec un autre contenu")
        self.engagements.ajouter(e)
        self._sauver("engagement", [e])
        return False

    def engagements_de(self, tid: str) -> list[Engagement]:
        return sorted((e for e in self.engagements if e.tontine == tid), key=lambda e: (e.signe_le, e.id))

    def a_signe(self, tid: str, mid: str) -> bool:
        return any(e.tontine == tid and e.membre == mid for e in self.engagements)

    def signalements_de(self, tid: str) -> list[Signalement]:
        return sorted((s for s in self.signalements if s.tontine == tid), key=lambda s: (s.cree_le, s.id))

    def enregistrer(self, c: Cotisation) -> tuple[bool, int]:
        """Enregistre une cotisation. Renvoie (doublon, solde du tour).

        Idempotent (RG3) : un même identifiant avec le même contenu est reconnu
        comme doublon et ne change pas le solde.
        """
        existante = self.cotisations.get(c.id)
        if existante is not None:
            if existante.meme_contenu(c):
                return True, self.solde(c.tontine, c.tour)
            raise ErreurMetier(409, f"l'identifiant {c.id} existe déjà avec un autre contenu")

        if c.montant <= 0:
            raise ErreurMetier(422, "le montant doit être positif")
        t = self.machine.tontine(c.tontine)
        if t["phase"] != LANCEE:
            raise ErreurMetier(409, f"tontine en phase {t['phase']} : cotisation refusée")
        if c.montant != t["montant"]:
            raise ErreurMetier(422, f"montant fixe de la tontine : {t['montant']} F (RG1)")
        if c.membre not in t["ordre"]:
            raise ErreurMetier(404, f"{c.membre} n'est pas membre de {c.tontine}")
        tour = self.machine.tour(c.tontine, c.tour)
        if tour["etat"] == VERSE:
            raise ErreurMetier(409, f"le tour {c.tour} est déjà versé")
        deja = [x for x in self.cotisations_tour(c.tontine, c.tour) if x.membre == c.membre]
        if deja:
            raise ErreurMetier(409, f"{c.membre} a déjà une cotisation pour le tour {c.tour} ({deja[0].id})")

        self.cotisations.ajouter(c)
        self._sauver("cotisation", [c])
        return False, self.solde(c.tontine, c.tour)

    # ------------------------------------------------------------ lectures
    def cotisations_tour(self, tid: str, n: int) -> list[Cotisation]:
        """Toutes les cotisations reçues pour un tour (y compris les doublons d'un membre)."""
        return sorted((c for c in self.cotisations if c.tontine == tid and c.tour == n), key=lambda c: c.id)

    def cotisations_comptees(self, tid: str, n: int) -> list[Cotisation]:
        """Une seule cotisation comptée par membre et par tour.

        Deux collecteurs hors connexion peuvent en avoir saisi deux pour le même
        membre, sur deux répliques différentes. On garde partout la même (plus
        petit identifiant) ; les autres sont à rembourser (`doublons_membre`).
        """
        retenues: dict[str, Cotisation] = {}
        for c in self.cotisations_tour(tid, n):
            retenues.setdefault(c.membre, c)
        return sorted(retenues.values(), key=lambda c: c.id)

    def doublons_membre(self, tid: str, n: int) -> list[Cotisation]:
        retenues = {c.id for c in self.cotisations_comptees(tid, n)}
        return [c for c in self.cotisations_tour(tid, n) if c.id not in retenues]

    def solde(self, tid: str, n: int) -> int:
        """RG4 : somme des cotisations reçues (une par membre)."""
        return sum(c.montant for c in self.cotisations_comptees(tid, n))

    def membres_payes(self, tid: str, n: int) -> set[str]:
        return {c.membre for c in self.cotisations_comptees(tid, n)}

    def manquants(self, tid: str, n: int) -> list[str]:
        t = self.machine.tontine(tid)
        payes = self.membres_payes(tid, n)
        return [m for m in t["ordre"] if m not in payes]

    def tour_complet(self, tid: str, n: int) -> bool:
        t = self.machine.tontine(tid)
        return t["phase"] == LANCEE and not self.manquants(tid, n)

    def membres(self, tid: str) -> list[Adhesion]:
        """Une version représentative par membre (voir `fiche` pour les conflits)."""
        cles = [c for c in self.adhesions.cles() if c.startswith(tid + "/")]
        return sorted((self.adhesions.valeur(c) for c in cles), key=lambda a: a.membre)

    def fiche(self, tid: str, mid: str) -> dict:
        """Toutes les versions actuelles de la fiche d'un membre, et le contexte à
        renvoyer pour la modifier (ou pour régler un conflit)."""
        cle = f"{tid}/{mid}"
        if cle not in self.adhesions:
            raise ErreurMetier(404, f"{mid} n'est pas inscrit à {tid}")
        return {
            "tontine": tid,
            "membre": mid,
            "en_conflit": self.adhesions.en_conflit(cle),
            "contexte": horloge.en_dict(self.adhesions.contexte(cle)),
            "versions": self.adhesions.versions(cle),
        }

    def membres_en_conflit(self, tid: str) -> list[str]:
        return sorted(a.membre for a in self.membres(tid) if self.adhesions.en_conflit(a.cle))

    # ------------------------------------------------------------ anti-entropie
    def etat(self) -> dict:
        return {
            "cotisations": list(self.cotisations),
            "adhesions": list(self.adhesions),
            "signalements": list(self.signalements),
            "engagements": list(self.engagements),
        }

    def fusionner(self, cotisations=(), adhesions=(), signalements=(), engagements=()) -> int:
        """Fusionne un état distant (union). Renvoie le nombre d'éléments nouveaux."""
        nc = self.cotisations.fusionner(cotisations)
        na = self.adhesions.fusionner(adhesions)
        ns = self.signalements.fusionner(signalements)
        ne = self.engagements.fusionner(engagements)
        self._sauver("cotisation", nc)
        self._sauver_membres(na)
        self._sauver("signalement", ns)
        self._sauver("engagement", ne)
        return len(nc) + len(na) + len(ns) + len(ne)
