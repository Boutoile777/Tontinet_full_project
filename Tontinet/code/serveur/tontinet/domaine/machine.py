"""Machine à états répliquée par Raft : les opérations critiques (CP).

Chaque réplique applique les mêmes commandes, dans le même ordre (celui du
journal Raft) : elles obtiennent donc le même état. Pour cela `appliquer` doit
être **déterministe** : ni heure, ni hasard, ni lecture d'un état local non
répliqué par Raft (comme les G-Set). Les vérifications qui dépendent des G-Set
(« tous les membres ont cotisé », « ces membres sont inscrits ») sont faites
par le leader *avant* de proposer la commande ; c'est sûr parce qu'un G-Set
ne fait que grossir : ce que le leader y a vu restera vrai.

Commandes (champ "op") :
  noop              entrée vide ajoutée par un nouveau leader (Raft §5.4.2)
  creer_tontine     id, nom, montant, nb_membres, frequence
  lancer            tontine, ordre (liste des membres = ordre des bénéficiaires),
                    tirage (vrai si l'ordre a été tiré au sort par le serveur)
  debut_versement   tontine, tour, beneficiaire, montant               (saga T1)
  etape_versement   tontine, tour, etape ("T2" ou "T3"), reference     (saga T2, T3)
  fin_versement     tontine, tour                                       (saga T4)
  echec_versement   tontine, tour, raison                    (compensation C1)

Comptes des collecteurs (créés par l'organisatrice, TP7) :
  compte_collecteur id, nom, empreinte (scrypt, jamais le mot de passe),
                    tontines (celles qu'il a le droit de saisir), provisoire
  mot_de_passe      collecteur, empreinte, provisoire       (revoque les jetons)
  revoquer          collecteur                    (déconnexion : revoque les jetons)
  demande_reinit    collecteur, le                (« mot de passe oublié »)

Comptes des membres (portail membre : lecture et notifications seulement) :
  compte_membre     id (« membre:<téléphone> »), empreinte
                    Créé par le membre lui-même à l'activation (téléphone + NPI
                    vérifiés par la réplique avant de proposer la commande).
                    `mot_de_passe` et `revoquer` servent aussi pour ces comptes.
"""
from __future__ import annotations


from .modeles import ErreurMetier

# Phases d'une tontine (ordre à sens unique)
CREEE, LANCEE, TERMINEE = "CREEE", "LANCEE", "TERMINEE"
# États d'un tour
OUVERT, EN_COURS, VERSE = "OUVERT", "VERSEMENT_EN_COURS", "VERSE"
# Rythme des cotisations : information pour les membres et le règlement (aucun
# calcul n'en dépend ; un tour se termine quand tout le monde a payé).
FREQUENCES = ("QUOTIDIENNE", "HEBDOMADAIRE", "QUINZAINE", "MENSUELLE", "BIMESTRIELLE",
              "TRIMESTRIELLE", "SEMESTRIELLE", "ANNUELLE")
# Plafond d'une cotisation (TP7) : une saisie aberrante ou falsifiée est refusée.
MONTANT_MAX = 1_000_000


class MachineEtats:
    def __init__(self):
        self.tontines: dict[str, dict] = {}
        self.comptes: dict[str, dict] = {}

    # ------------------------------------------------------------ lecture
    def tontine(self, tid: str) -> dict:
        t = self.tontines.get(tid)
        if t is None:
            raise ErreurMetier(404, f"tontine inconnue : {tid}")
        return t

    def tour(self, tid: str, numero: int) -> dict:
        t = self.tontine(tid)
        if t["phase"] == CREEE:
            raise ErreurMetier(409, "la tontine n'est pas encore lancée")
        if not 1 <= numero <= t["nb_membres"]:
            raise ErreurMetier(404, f"tour {numero} inexistant (1 à {t['nb_membres']})")
        return t["tours"][str(numero)]

    def tour_courant(self, tid: str) -> int | None:
        """Premier tour non versé, ou None si la tontine est terminée/non lancée."""
        t = self.tontine(tid)
        if t["phase"] != LANCEE:
            return None
        for n in range(1, t["nb_membres"] + 1):
            if t["tours"][str(n)]["etat"] != VERSE:
                return n
        return None

    def compte(self, cid: str) -> dict:
        c = self.comptes.get(cid)
        if c is None:
            raise ErreurMetier(404, f"collecteur inconnu : {cid}")
        return c

    def compte_public(self, cid: str) -> dict:
        c = self.compte(cid)
        return {"id": cid, "nom": c["nom"], "tontines": list(c["tontines"]),
                "provisoire": c["provisoire"], "demande_reinit": c.get("demande_reinit")}

    def peut_saisir(self, cid: str, tid: str) -> bool:
        c = self.comptes.get(cid, {})
        return c.get("role") != "membre" and tid in c.get("tontines", ())

    def collecteurs(self) -> list[str]:
        """Comptes des collecteurs (sans ceux des membres)."""
        return sorted(c for c, v in self.comptes.items() if v.get("role") != "membre")

    # ------------------------------------------------------------ écriture
    def appliquer(self, cmd: dict) -> dict:
        op = cmd.get("op")
        methode = getattr(self, f"_op_{op}", None)
        if methode is None:
            raise ErreurMetier(422, f"commande inconnue : {op}")
        return methode(cmd)

    def _op_noop(self, cmd):
        return {}

    def _op_creer_tontine(self, cmd):
        tid = cmd["id"]
        params = {
            "nom": cmd["nom"],
            "montant": int(cmd["montant"]),
            "nb_membres": int(cmd["nb_membres"]),
            "frequence": cmd.get("frequence", "HEBDOMADAIRE"),
        }
        if params["montant"] <= 0 or params["nb_membres"] < 2:
            raise ErreurMetier(422, "montant > 0 et au moins 2 membres exigés")
        if params["montant"] > MONTANT_MAX:
            raise ErreurMetier(422, f"montant plafonné à {MONTANT_MAX} F")
        if params["frequence"] not in FREQUENCES:
            raise ErreurMetier(422, f"fréquence attendue : {FREQUENCES}")
        existante = self.tontines.get(tid)
        if existante is not None:
            # PUT idempotent : même contenu -> succès ; contenu différent -> conflit
            if {k: existante[k] for k in params} == params:
                return {"tontine": tid, "deja": True}
            raise ErreurMetier(409, f"la tontine {tid} existe déjà avec d'autres paramètres")
        self.tontines[tid] = {"id": tid, **params, "phase": CREEE, "ordre": [], "tours": {}}
        return {"tontine": tid, "deja": False}

    def _op_lancer(self, cmd):
        t = self.tontine(cmd["tontine"])
        ordre = list(cmd["ordre"])
        if t["phase"] != CREEE:
            # PUT idempotent. Un tirage au sort est refait à chaque réémission : il
            # donnerait un autre ordre. On le reconnaît donc comme doublon quel que
            # soit l'ordre tiré, et on renvoie l'ordre déjà figé. C'est le cas d'une
            # réponse perdue, ou d'un 503 suivi d'une validation tardive.
            if t["ordre"] == ordre or cmd.get("tirage"):
                return {"tontine": t["id"], "deja": True, "ordre": t["ordre"]}
            raise ErreurMetier(409, "tontine déjà lancée avec un autre ordre : plus rien n'est modifiable")
        if len(ordre) != t["nb_membres"] or len(set(ordre)) != len(ordre):
            raise ErreurMetier(422, f"l'ordre doit contenir les {t['nb_membres']} membres, sans répétition")
        t["phase"] = LANCEE
        t["ordre"] = ordre
        t["tours"] = {
            str(i + 1): {"numero": i + 1, "etat": OUVERT, "beneficiaire": m,
                         "etape": None, "references": {}, "echecs": 0}
            for i, m in enumerate(ordre)
        }
        return {"tontine": t["id"], "deja": False, "ordre": ordre}

    def _op_debut_versement(self, cmd):
        tid, n = cmd["tontine"], int(cmd["tour"])
        tour = self.tour(tid, n)
        if tour["etat"] != OUVERT:
            # Cœur de RG5 : un tour n'est versé qu'une fois, même si la
            # vérification est déclenchée deux fois.
            raise ErreurMetier(409, f"tour {n} déjà {tour['etat'].lower()}")
        courant = self.tour_courant(tid)
        if courant != n:
            raise ErreurMetier(409, f"le tour en cours est le tour {courant}")
        tour.update(etat=EN_COURS, etape="T1", montant=int(cmd["montant"]))
        return {"tontine": tid, "tour": n, "etape": "T1"}

    def _op_etape_versement(self, cmd):
        tour = self.tour(cmd["tontine"], int(cmd["tour"]))
        if tour["etat"] != EN_COURS:
            raise ErreurMetier(409, "aucun versement en cours pour ce tour")
        tour["etape"] = cmd["etape"]
        tour["references"][cmd["etape"]] = cmd.get("reference", "")
        return {"etape": cmd["etape"]}

    def _op_fin_versement(self, cmd):
        tid, n = cmd["tontine"], int(cmd["tour"])
        tour = self.tour(tid, n)
        if tour["etat"] == VERSE:
            return {"deja": True}
        if tour["etat"] != EN_COURS:
            raise ErreurMetier(409, "aucun versement en cours pour ce tour")
        tour.update(etat=VERSE, etape="T4")
        t = self.tontines[tid]
        if all(x["etat"] == VERSE for x in t["tours"].values()):
            t["phase"] = TERMINEE
        return {"tontine": tid, "tour": n, "beneficiaire": tour["beneficiaire"]}

    def _op_echec_versement(self, cmd):
        tour = self.tour(cmd["tontine"], int(cmd["tour"]))
        if tour["etat"] != EN_COURS:
            return {"deja": True}
        # Compensation C1 : le tour redevient ouvert, le versement sera retenté.
        tour.update(etat=OUVERT, etape="C1", derniere_erreur=cmd.get("raison", ""))
        tour["echecs"] += 1
        return {"etape": "C1"}

    # ------------------------------------------------------------ comptes
    def _op_compte_collecteur(self, cmd):
        cid = cmd["id"]
        existant = self.comptes.get(cid)
        if existant is None:
            if not cmd.get("empreinte"):
                raise ErreurMetier(422, "mot de passe obligatoire pour un nouveau compte")
            self.comptes[cid] = {"nom": cmd["nom"], "empreinte": cmd["empreinte"],
                                 "tontines": list(cmd.get("tontines", [])),
                                 "provisoire": bool(cmd.get("provisoire", True)),
                                 "generation": 0, "demande_reinit": None}
            return {"collecteur": cid, "deja": False}
        existant["nom"] = cmd["nom"]
        existant["tontines"] = list(cmd.get("tontines", []))
        if cmd.get("empreinte"):
            self._changer(existant, cmd["empreinte"], bool(cmd.get("provisoire", True)))
        return {"collecteur": cid, "deja": True}

    def _op_compte_membre(self, cmd):
        cid = cmd["id"]
        if cid in self.comptes:
            return {"compte": cid, "deja": True}
        self.comptes[cid] = {"role": "membre", "nom": "", "empreinte": cmd["empreinte"], "tontines": [],
                             "provisoire": False, "generation": 0, "demande_reinit": None}
        return {"compte": cid, "deja": False}

    @staticmethod
    def _changer(compte, empreinte, provisoire):
        compte.update(empreinte=empreinte, provisoire=provisoire, demande_reinit=None)
        compte["generation"] += 1

    def _op_mot_de_passe(self, cmd):
        self._changer(self.compte(cmd["collecteur"]), cmd["empreinte"], bool(cmd.get("provisoire", False)))
        return {"collecteur": cmd["collecteur"]}

    def _op_revoquer(self, cmd):
        self.compte(cmd["collecteur"])["generation"] += 1
        return {"collecteur": cmd["collecteur"]}

    def _op_demande_reinit(self, cmd):
        c = self.comptes.get(cmd["collecteur"])
        if c is not None:
            c["demande_reinit"] = cmd.get("le", "")
        return {}
