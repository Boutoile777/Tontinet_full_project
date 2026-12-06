"""API REST de TontiNet (FastAPI) — module 2, leçon 2.3.1.

Toutes les écritures sont des PUT sur une ressource dont l'identifiant est
choisi par le client : la réémission est sans danger (idempotence, RG3).
Les cotisations sont payées en espèces au collecteur (RG2).

Codes : 200 succès (avec `doublon` quand la requête avait déjà été traitée),
404 inconnu, 409 conflit avec l'état, 422 données invalides,
503 pas de majorité : réessayer.

La documentation interactive (contrat OpenAPI) est servie sur /docs.
"""
from __future__ import annotations

import random
import re

from fastapi import Depends, FastAPI, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

from .domaine import horloge
from .auth import PREFIXE_MEMBRE, Session, hacher, telephone_normalise
from .domaine.machine import FREQUENCES, MONTANT_MAX
from .domaine.modeles import Cotisation, Engagement, ErreurMetier, Signalement, masquer_npi, masquer_telephone


# ------------------------------------------------------------ schémas
class TontineIn(BaseModel):
    nom: str = Field(min_length=1)
    montant: int = Field(gt=0, le=MONTANT_MAX,
                         description="Montant fixe d'une cotisation, en francs CFA (RG1), plafonné")
    nb_membres: int = Field(ge=2, description="Nombre de membres = nombre de tours")
    frequence: str = Field("HEBDOMADAIRE", description=f"Une de {FREQUENCES}")


class MembreIn(BaseModel):
    nom: str = Field(min_length=1)
    prenom: str = ""
    age: int = Field(0, ge=0, le=120, description="0 : non renseigné")
    telephone: str | None = Field(None, min_length=4,
                                  description="Obligatoire pour une inscription ; absent = numéro inchangé")
    npi: str | None = Field(None, pattern=r"^[0-9]{10}$",
                            description="NPI à 10 chiffres ; absent = inchangé (lu seulement masqué, RG7)")
    quartier: str = ""
    profession: str = ""
    collecteur: str = Field("", description="Collecteur qui suit ce membre")
    auteur: str = Field("", description="Qui écrit cette version (collecteur, organisatrice). "
                                        "Par défaut : le collecteur, sinon « organisatrice »")
    contexte: dict[str, int] = Field(
        default_factory=dict,
        description="Version vectorielle de la fiche telle que l'auteur l'a lue (champ `contexte` de "
                    "GET …/membres/{m}). Vide pour une première saisie. Pour régler un conflit, "
                    "renvoyer le contexte affiché : il succède à toutes les versions concurrentes.")


class LancementIn(BaseModel):
    ordre: list[str] | None = Field(None, description="Ordre des bénéficiaires ; absent = tirage au sort")


class CotisationIn(BaseModel):
    tontine: str
    tour: int = Field(ge=1)
    membre: str
    montant: int
    collecteur: str = Field("", description="Collecteur qui a encaissé les espèces")
    cree_le: str = Field("", description="Heure du téléphone, informative seulement")


class EngagementIn(BaseModel):
    tontine: str
    membre: str = Field(min_length=1)
    reglement_version: str = Field(min_length=1)
    reglement_empreinte: str = Field(pattern=r"^[0-9a-f]{64}$", description="SHA-256 du texte lu")
    signature_png: str = Field(min_length=20, max_length=200_000, description="PNG en base64")
    collecteur: str = ""
    signe_le: str = ""


# L'adresse e-mail du collecteur est son identifiant.
EMAIL = r"^[^@\s]+@[^@\s]+\.[^@\s]+$"


class ConnexionIn(BaseModel):
    email: str = Field(min_length=3, description="Adresse e-mail du collecteur (son identifiant)")
    mot_de_passe: str = Field(min_length=1)


class RafraichirIn(BaseModel):
    rafraichissement: str


class OubliIn(BaseModel):
    email: str = Field(min_length=3)


class ChangementIn(BaseModel):
    ancien: str = Field(min_length=1)
    nouveau: str = Field(min_length=8, description="8 caractères au moins")


class CompteIn(BaseModel):
    nom: str = Field(min_length=1)
    tontines: list[str] = Field(default_factory=list, description="Tontines que ce collecteur peut saisir")
    mot_de_passe: str | None = Field(None, min_length=8,
                                     description="Mot de passe provisoire : le collecteur le change à sa connexion")


class ReinitIn(BaseModel):
    mot_de_passe: str = Field(min_length=8, description="Mot de passe provisoire")


class ActivationIn(BaseModel):
    telephone: str = Field(min_length=4, description="Numéro donné au collecteur à l'inscription")
    npi: str = Field(pattern=r"^[0-9]{10}$", description="NPI à 10 chiffres, celui de la fiche")
    mot_de_passe: str = Field(min_length=8, description="Mot de passe choisi par le membre")


class ConnexionOrganisatriceIn(BaseModel):
    mot_de_passe: str = Field(max_length=200)


class ConnexionMembreIn(BaseModel):
    telephone: str = Field(min_length=4)
    mot_de_passe: str = Field(min_length=1)


class SignalementIn(BaseModel):
    tontine: str
    collecteur: str = Field(min_length=1)
    message: str = Field(min_length=1, max_length=1000)
    membre: str = ""
    cree_le: str = ""


def creer_api(rep) -> FastAPI:
    """`rep` : la Replique (voir app.py) qui porte registre, nœud Raft, etc."""
    app = FastAPI(
        title="TontiNet — API d'une réplique",
        version="2.0",
        description="Service réparti de tontine numérique (cours INF2324). "
                    "Toute réplique accepte les écritures ; les opérations critiques passent par le leader Raft.",
    )
    reg = rep.registre
    machine = rep.machine
    auth = rep.auth

    # ------------------------------------------------ contrôle d'accès (TP7)
    # Le serveur ne fait jamais confiance à l'application : il revérifie qui
    # écrit, et pour quelle tontine.
    async def session(request: Request) -> Session:
        # Lire ses écritures : rattraper le journal Raft si le jeton est plus récent que nous.
        await rep.noeud.attendre(lambda: not auth.en_retard_pour(request.headers))
        s = auth.session(request.headers)
        if s.provisoire and request.url.path not in ("/compte/mot-de-passe", "/deconnexion"):
            raise ErreurMetier(403, "mot de passe provisoire : le changer d'abord")
        if s.membre and request.url.path not in ROUTES_MEMBRE:
            raise ErreurMetier(403, "réservé aux collecteurs et à l'organisatrice")
        return s

    async def session_membre(s: Session = Depends(session)) -> Session:
        if not s.membre:
            raise ErreurMetier(403, "réservé au portail membre")
        return s

    async def verifier_mot_de_passe(cid: str, mot_de_passe: str) -> str:
        """Un suiveur peut avoir un battement de retard sur un mot de passe changé
        via une autre réplique : en cas de refus, il rattrape puis revérifie."""
        if rep.noeud.role != "LEADER":
            try:
                return auth.verifier_identifiants(cid, mot_de_passe, compter=False)
            except ErreurMetier as e:
                if e.code != 401:
                    raise
            await rep.noeud.attendre(lambda: False, delai=2 * rep.noeud.battement + 0.1)
        return auth.verifier_identifiants(cid, mot_de_passe)

    async def organisatrice(s: Session = Depends(session)) -> Session:
        if not s.organisatrice:
            raise ErreurMetier(403, "réservé à l'organisatrice")
        return s

    def droit(s: Session, tid: str):
        if not s.organisatrice and not machine.peut_saisir(s.collecteur, tid):
            raise ErreurMetier(403, f"la tontine {tid} n'est pas confiée à ce collecteur")

    def fiche_publique(tid: str, mid: str) -> dict:
        f = reg.fiche(tid, mid)
        f["versions"] = [{**v.vers_dict(), "telephone": masquer_telephone(v.telephone), "npi": masquer_npi(v.npi)}
                         for v in f["versions"]]
        return {**f, "replique": rep.id}

    async def a_jour(tid: str, lancee: bool = False):
        """Laisse un suiveur rattraper le journal Raft avant de juger (lire ses écritures)."""
        await rep.noeud.attendre(
            lambda: tid in machine.tontines and (not lancee or machine.tontines[tid]["phase"] != "CREEE"))

    @app.exception_handler(ErreurMetier)
    async def _erreur_metier(request: Request, e: ErreurMetier):
        entetes = {"Retry-After": "2"} if e.code == 503 else {}
        return JSONResponse(status_code=e.code, content={"detail": e.message, "replique": rep.id}, headers=entetes)

    @app.middleware("http")
    async def _entete_replique(request: Request, suite):
        reponse = await suite(request)
        reponse.headers["X-Replique"] = rep.id  # transparence de réplication… sauf pour la démo
        return reponse

    # ======================================================== supervision
    @app.get("/sante", tags=["supervision"])
    async def sante():
        return {"ok": True, "replique": rep.id}

    @app.get("/etat", tags=["supervision"])
    async def etat():
        return {
            **rep.noeud.infos(),
            "pairs_joignables": rep.replicateur.joignables,
            "cotisations": len(reg.cotisations),
            "adhesions": len(reg.adhesions),
            "tontines": len(machine.tontines),
        }

    # ======================================================== tontines (CP, via Raft)
    @app.put("/tontines/{tid}", tags=["tontines"])
    async def creer_tontine(tid: str, corps: TontineIn, _: Session = Depends(organisatrice)):
        res = await rep.noeud.soumettre({"op": "creer_tontine", "id": tid, **corps.model_dump()})
        return {"tontine": tid, "doublon": res.get("deja", False), "replique": rep.id}

    @app.get("/tontines", tags=["tontines"])
    async def lister_tontines(s: Session = Depends(session)):
        """Les tontines confiées au collecteur (toutes pour l'organisatrice)."""
        return [{"id": t["id"], "nom": t["nom"], "phase": t["phase"]} for t in machine.tontines.values()
                if s.organisatrice or machine.peut_saisir(s.collecteur, t["id"])]

    @app.get("/tontines/{tid}", tags=["tontines"])
    async def lire_tontine(tid: str, s: Session = Depends(session)):
        await a_jour(tid)
        droit(s, tid)
        t = machine.tontine(tid)
        return {
            **{k: t[k] for k in ("id", "nom", "montant", "nb_membres", "frequence", "phase", "ordre")},
            "tour_courant": machine.tour_courant(tid),
            "membres": [
                {"membre": a.membre, "nom": a.nom, "prenom": a.prenom, "age": a.age,
                 "telephone": masquer_telephone(a.telephone), "collecteur": a.collecteur,
                 "npi": masquer_npi(a.npi), "quartier": a.quartier, "profession": a.profession,
                 "signe": reg.a_signe(tid, a.membre),
                 "en_conflit": reg.adhesions.en_conflit(a.cle),
                 "contexte": horloge.en_dict(reg.adhesions.contexte(a.cle))}
                for a in reg.membres(tid)
            ],
            "tours": [
                {"numero": x["numero"], "etat": x["etat"], "beneficiaire": x["beneficiaire"]}
                for x in t["tours"].values()
            ],
            "replique": rep.id,
        }

    @app.put("/tontines/{tid}/membres/{mid}", tags=["membres"])
    async def ecrire_membre(tid: str, mid: str, corps: MembreIn, s: Session = Depends(session)):
        """Inscrit un membre (avant le lancement) ou modifie sa fiche (à tout moment).

        Réponse `statut` : `nouvelle` (version enregistrée), `doublon` (requête
        déjà traitée), `obsolete` (une version plus récente existe déjà : rien
        n'est changé). `en_conflit` : des versions concurrentes aux valeurs
        différentes coexistent ; voir GET …/membres/{m}.
        """
        await a_jour(tid)
        droit(s, tid)
        champs = corps.model_dump()
        if not s.organisatrice:
            champs["auteur"] = s.collecteur  # l'auteur est celui de la session, pas celui annoncé
        cle = f"{tid}/{mid}"
        avant = reg.adhesions.valeur(cle) if cle in reg.adhesions else None
        statut = reg.ecrire_membre(tid, mid, **champs)
        if statut == "nouvelle":
            rep.replicateur.signaler()
        f = reg.fiche(tid, mid)
        if statut == "nouvelle" and avant is not None:
            # RG6 : le membre est prévenu que sa fiche a changé (noms des champs seulement, RG7).
            apres = reg.adhesions.valeur(cle)
            changes = [libelle for attr, libelle in CHAMPS_FICHE
                       if getattr(avant, attr) != getattr(apres, attr)]
            if changes:
                par = "l'organisatrice" if s.organisatrice else (
                    machine.comptes.get(s.collecteur, {}).get("nom") or s.collecteur)
                version = "-".join(f"{k}{v}" for k, v in sorted(f["contexte"].items()))
                rep.notifieur.fiche_modifiee(tid, mid, changes, par, version)
        return {"tontine": tid, "membre": mid, "statut": statut, "doublon": statut == "doublon",
                "en_conflit": f["en_conflit"], "contexte": f["contexte"], "replique": rep.id}

    @app.get("/tontines/{tid}/membres/{mid}", tags=["membres"])
    async def lire_membre(tid: str, mid: str, s: Session = Depends(session)):
        """Fiche d'un membre : ses versions actuelles (plusieurs en cas de conflit) et
        le `contexte` à renvoyer pour la modifier."""
        await a_jour(tid)
        droit(s, tid)
        machine.tontine(tid)
        return fiche_publique(tid, mid)

    @app.get("/tontines/{tid}/conflits", tags=["membres"])
    async def lister_conflits(tid: str, s: Session = Depends(session)):
        """Fiches modifiées en parallèle par plusieurs auteurs, à régler par l'organisatrice."""
        await a_jour(tid)
        machine.tontine(tid)
        droit(s, tid)
        return {"tontine": tid, "membres": [fiche_publique(tid, m) for m in reg.membres_en_conflit(tid)],
                "replique": rep.id}

    @app.put("/tontines/{tid}/lancement", tags=["tontines"])
    async def lancer(tid: str, corps: LancementIn, _: Session = Depends(organisatrice)):
        await a_jour(tid)
        t = machine.tontine(tid)
        inscrits = [a.membre for a in reg.membres(tid)]
        if len(inscrits) < t["nb_membres"]:
            # Une inscription saisie ailleurs est peut-être en route : un tour d'anti-entropie.
            await rep.replicateur.synchroniser()
            inscrits = [a.membre for a in reg.membres(tid)]
        if corps.ordre is None:
            ordre = inscrits[:]
            random.shuffle(ordre)  # tirage fait ici, puis figé dans le journal Raft
        else:
            ordre = corps.ordre
        inconnus = [m for m in ordre if m not in inscrits]
        if inconnus:
            raise ErreurMetier(409, f"membres non inscrits : {inconnus}")
        res = await rep.noeud.soumettre(
            {"op": "lancer", "tontine": tid, "ordre": ordre, "tirage": corps.ordre is None})
        # L'ordre renvoyé est celui de la machine à états (le leader), pas le tirage local :
        # en cas de doublon, c'est l'ordre figé lors du premier lancement.
        return {"tontine": tid, "ordre": res["ordre"], "doublon": res.get("deja", False), "replique": rep.id}

    # ======================================================== tours
    @app.get("/tontines/{tid}/tours/{n}", tags=["tours"])
    async def lire_tour(tid: str, n: int, s: Session = Depends(session)):
        await a_jour(tid, lancee=True)
        droit(s, tid)
        tour = machine.tour(tid, n)
        return {
            "tontine": tid,
            "tour": n,
            "etat": tour["etat"],
            "etape_saga": tour["etape"],
            "beneficiaire": tour["beneficiaire"],
            "solde": reg.solde(tid, n),
            "montant_verse": tour.get("montant") if tour["etat"] != "OUVERT" else None,
            "attendu": machine.tontine(tid)["montant"] * machine.tontine(tid)["nb_membres"],
            "payes": sorted(reg.membres_payes(tid, n)),
            "manquants": reg.manquants(tid, n),
            "doublons_a_rembourser": [c.id for c in reg.doublons_membre(tid, n)],
            "replique": rep.id,
        }

    @app.get("/tontines/{tid}/tours/{n}/solde", tags=["tours"])
    async def solde(tid: str, n: int, s: Session = Depends(session)):
        await a_jour(tid, lancee=True)
        droit(s, tid)
        machine.tour(tid, n)
        return {"tontine": tid, "tour": n, "solde": reg.solde(tid, n), "replique": rep.id}

    @app.get("/tontines/{tid}/cotisations", tags=["cotisations"])
    async def lister_cotisations(tid: str, s: Session = Depends(session)):
        await a_jour(tid)
        droit(s, tid)
        machine.tontine(tid)
        return [c.vers_dict() for c in sorted(reg.cotisations, key=lambda c: (c.tour, c.id)) if c.tontine == tid]

    # ======================================================== cotisations (AP, G-Set)
    @app.put("/cotisations/{cid}", tags=["cotisations"])
    async def enregistrer(cid: str, corps: CotisationIn, s: Session = Depends(session)):
        await a_jour(corps.tontine, lancee=True)
        droit(s, corps.tontine)
        champs = corps.model_dump()
        if not s.organisatrice:
            if champs["collecteur"] not in ("", s.collecteur):
                raise ErreurMetier(403, "un collecteur ne saisit qu'en son nom")
            champs["collecteur"] = s.collecteur
        c = Cotisation(id=cid, **champs)
        doublon, solde_tour = reg.enregistrer(c)
        if not doublon:
            rep.replicateur.signaler()
            rep.notifieur.cotisation_enregistree(c, solde_tour)
            rep.saga.reveiller()
        return {"id": cid, "doublon": doublon, "solde_tour": solde_tour, "replique": rep.id}

    # ======================================================== engagements (AP, G-Set)
    @app.put("/engagements/{eid}", tags=["membres"])
    async def engager(eid: str, corps: EngagementIn, s: Session = Depends(session)):
        """Règlement lu et signé par un membre à son inscription. Idempotent."""
        await a_jour(corps.tontine)
        droit(s, corps.tontine)
        doublon = reg.engager(Engagement(id=eid, **corps.model_dump()))
        if not doublon:
            rep.replicateur.signaler()
        return {"id": eid, "doublon": doublon, "replique": rep.id}

    @app.get("/tontines/{tid}/engagements", tags=["membres"])
    async def lister_engagements(tid: str, _: Session = Depends(organisatrice)):
        """Règlements signés (pour l'organisatrice), signatures comprises."""
        await a_jour(tid)
        machine.tontine(tid)
        return {"tontine": tid, "engagements": [e.vers_dict() for e in reg.engagements_de(tid)],
                "replique": rep.id}

    # ======================================================== signalements (AP, G-Set)
    @app.put("/signalements/{sid}", tags=["signalements"])
    async def signaler(sid: str, corps: SignalementIn, s: Session = Depends(session)):
        """Un collecteur prévient l'organisatrice d'un problème (conflit sur une
        fiche…). Idempotent : l'identifiant est créé sur le téléphone."""
        await a_jour(corps.tontine)
        droit(s, corps.tontine)
        if not s.organisatrice and corps.collecteur != s.collecteur:
            raise ErreurMetier(403, "un collecteur ne signale qu'en son nom")
        s = Signalement(id=sid, **corps.model_dump())
        doublon = reg.signaler(s)
        if not doublon:
            rep.replicateur.signaler()
            rep.notifieur.publier(f"tontinet/{s.tontine}/signalements",
                                  {"type": "signalement", "id_evenement": f"signalement-{sid}", **s.vers_dict()})
        return {"id": sid, "doublon": doublon, "replique": rep.id}

    @app.get("/tontines/{tid}/signalements", tags=["signalements"])
    async def lister_signalements(tid: str, _: Session = Depends(organisatrice)):
        """Signalements des collecteurs, pour l'organisatrice."""
        await a_jour(tid)
        machine.tontine(tid)
        return {"tontine": tid, "signalements": [s.vers_dict() for s in reg.signalements_de(tid)],
                "replique": rep.id}

    @app.get("/cotisations/{cid}", tags=["cotisations"])
    async def lire_cotisation(cid: str, s: Session = Depends(session)):
        c = reg.cotisations.get(cid)
        if c is None:
            raise ErreurMetier(404, f"cotisation inconnue : {cid}")
        droit(s, c.tontine)
        return {**c.vers_dict(), "replique": rep.id}

    # ======================================================== connexion (TP7)
    @app.post("/connexion", tags=["connexion"])
    async def connexion(corps: ConnexionIn):
        """Identifiant + mot de passe -> jeton d'accès (15 min) et de rafraîchissement (30 j)."""
        cid = await verifier_mot_de_passe(corps.email, corps.mot_de_passe)
        return auth.jetons(cid)

    @app.post("/connexion/rafraichir", tags=["connexion"])
    async def rafraichir(corps: RafraichirIn):
        # Jeton émis par une réplique plus à jour (après un nouveau mot de passe) : rattraper d'abord.
        await rep.noeud.attendre(lambda: not auth.en_retard_pour_jeton(corps.rafraichissement))
        charge = auth.lire(corps.rafraichissement, "rafraichissement")
        return auth.jetons(charge["sub"])

    @app.post("/connexion/oubli", tags=["connexion"])
    async def oubli(corps: OubliIn):
        """« Mot de passe oublié » : prévient l'organisatrice, qui donnera un mot de
        passe provisoire. Réponse identique que le compte existe ou non."""
        cid = corps.email.strip().lower()
        if cid in machine.comptes:
            await rep.noeud.soumettre({"op": "demande_reinit", "collecteur": cid,
                                       "le": horloge_murale()})
        return {"message": "Demande transmise à l'organisatrice si ce compte existe."}

    @app.post("/compte/mot-de-passe", tags=["connexion"])
    async def changer_mot_de_passe(corps: ChangementIn, s: Session = Depends(session)):
        if s.organisatrice:
            raise ErreurMetier(403, "réservé à un collecteur ou à un membre")
        await verifier_mot_de_passe(s.compte, corps.ancien)
        avant = machine.compte(s.compte)["generation"]
        await rep.noeud.soumettre({"op": "mot_de_passe", "collecteur": s.compte,
                                   "empreinte": hacher(corps.nouveau), "provisoire": False})
        # Sur un suiveur, attendre d'avoir appliqué la commande avant de signer les jetons.
        await rep.noeud.attendre(lambda: machine.comptes[s.compte]["generation"] > avant)
        return auth.jetons(s.compte)  # les anciens jetons sont révoqués : en voici de nouveaux

    @app.post("/deconnexion", tags=["connexion"])
    async def deconnexion(s: Session = Depends(session)):
        """Révoque toutes les sessions du collecteur (téléphone perdu, départ…)."""
        if not s.organisatrice:
            await rep.noeud.soumettre({"op": "revoquer", "collecteur": s.compte})
        return {"ok": True}

    # ======================================================== tableau de bord (organisatrice)
    @app.post("/organisatrice/connexion", tags=["tableau de bord"])
    async def connexion_organisatrice(corps: ConnexionOrganisatriceIn):
        """Mot de passe de l'organisatrice -> jeton d'accès de 8 h (tableau de bord web)."""
        return auth.connexion_organisatrice(corps.mot_de_passe)

    @app.get("/organisatrice/mqtt", tags=["tableau de bord"])
    async def mqtt_organisatrice(_: Session = Depends(organisatrice)):
        """Accès au flux temps réel (MQTT sur WebSocket, chemin /mqtt de Nginx).
        Donné après la connexion : le mot de passe n'est jamais dans le code de la page.
        Le compte `organisatrice` ne peut que lire les événements et les signalements."""
        if not rep.config.mqtt_mot_de_passe_organisatrice:
            raise ErreurMetier(503, "flux temps réel non configuré")
        return {"utilisateur": "organisatrice", "mot_de_passe": rep.config.mqtt_mot_de_passe_organisatrice,
                "chemin": "/mqtt", "sujets": ["tontinet/+/evenements", "tontinet/+/signalements"]}

    # ======================================================== comptes (organisatrice)
    @app.put("/collecteurs/{cid}", tags=["comptes"])
    async def ecrire_compte(cid: str, corps: CompteIn, _: Session = Depends(organisatrice)):
        """Crée le compte d'un collecteur (mot de passe provisoire) ou change ses tontines.
        `cid` : l'adresse e-mail du collecteur, qui lui sert d'identifiant."""
        cid = cid.strip().lower()
        if not re.match(EMAIL, cid):
            raise ErreurMetier(422, "l'identifiant d'un collecteur est son adresse e-mail")
        res = await rep.noeud.soumettre({
            "op": "compte_collecteur", "id": cid, "nom": corps.nom, "tontines": corps.tontines,
            "empreinte": hacher(corps.mot_de_passe) if corps.mot_de_passe else "", "provisoire": True})
        await rep.noeud.attendre(lambda: cid in machine.comptes)
        return {**machine.compte_public(cid), "doublon": res.get("deja", False)}

    @app.put("/collecteurs/{cid}/mot-de-passe", tags=["comptes"])
    async def reinitialiser(cid: str, corps: ReinitIn, _: Session = Depends(organisatrice)):
        """Répond à « mot de passe oublié » : mot de passe provisoire, sessions révoquées."""
        cid = cid.strip().lower()
        avant = machine.compte(cid)["generation"]
        await rep.noeud.soumettre({"op": "mot_de_passe", "collecteur": cid,
                                   "empreinte": hacher(corps.mot_de_passe), "provisoire": True})
        # Sur un suiveur, répondre avec l'état après la commande (lire ses écritures).
        await rep.noeud.attendre(lambda: machine.comptes[cid]["generation"] > avant)
        return machine.compte_public(cid)

    @app.get("/collecteurs", tags=["comptes"])
    async def lister_comptes(_: Session = Depends(organisatrice)):
        """Comptes des collecteurs ; `demande_reinit` : mot de passe oublié en attente."""
        return [machine.compte_public(c) for c in machine.collecteurs()]

    # ======================================================== portail membre (RG6)
    # Le membre ne saisit rien : il lit ses tontines et reçoit ses notifications.
    def fiches_du_telephone(tel: str, npi: str | None = None) -> list[tuple[str, str]]:
        """(tontine, membre) des fiches dont une version actuelle porte ce numéro
        (et ce NPI, pour l'activation)."""
        trouves = []
        for cle in reg.adhesions.cles():
            for v in reg.adhesions.versions(cle):
                if telephone_normalise(v.telephone) == tel and (npi is None or v.npi == npi):
                    trouves.append((v.tontine, v.membre))
                    break
        return sorted(trouves)

    @app.post("/membres/activation", tags=["portail membre"])
    async def activer(corps: ActivationIn):
        """Première connexion d'un membre : son téléphone et son NPI (ceux de sa fiche,
        saisis par le collecteur à l'inscription), et le mot de passe qu'il choisit."""
        tel = telephone_normalise(corps.telephone)
        cid = PREFIXE_MEMBRE + tel
        auth.limiter(cid)
        if cid in machine.comptes:
            raise ErreurMetier(409, "compte déjà activé : se connecter avec son mot de passe")
        if not fiches_du_telephone(tel, corps.npi):
            auth.echec(cid)
            raise ErreurMetier(401, "téléphone ou NPI incorrect")
        await rep.noeud.soumettre({"op": "compte_membre", "id": cid, "empreinte": hacher(corps.mot_de_passe)})
        await rep.noeud.attendre(lambda: cid in machine.comptes)
        return auth.jetons(cid)

    @app.post("/membres/connexion", tags=["portail membre"])
    async def connexion_membre(corps: ConnexionMembreIn):
        cid = await verifier_mot_de_passe(PREFIXE_MEMBRE + telephone_normalise(corps.telephone),
                                          corps.mot_de_passe)
        return auth.jetons(cid)

    @app.get("/membre/moi", tags=["portail membre"])
    async def moi(s: Session = Depends(session_membre)):
        """Les tontines du membre, ses cotisations, les bénéficiaires, et ses
        identifiants MQTT : il ne peut s'abonner qu'à ses propres sujets."""
        tontines, sujets = [], []
        for tid, mid in fiches_du_telephone(s.membre):
            t = machine.tontines.get(tid)
            if t is None:
                continue
            noms = {a.membre: (f"{a.prenom} {a.nom}".strip()) for a in reg.membres(tid)}
            a_moi = reg.adhesions.valeur(f"{tid}/{mid}")
            tours = [{
                "numero": x["numero"], "etat": x["etat"], "beneficiaire": x["beneficiaire"],
                "beneficiaire_nom": noms.get(x["beneficiaire"], x["beneficiaire"]),
                "j_ai_paye": mid in reg.membres_payes(tid, x["numero"]),
            } for x in sorted(t["tours"].values(), key=lambda x: x["numero"])]
            cotisations = sorted(
                ({"id": c.id, "tour": c.tour, "montant": c.montant, "cree_le": c.cree_le,
                  "collecteur": machine.comptes.get(c.collecteur, {}).get("nom") or c.collecteur}
                 for c in reg.cotisations if c.tontine == tid and c.membre == mid),
                key=lambda c: (c["tour"], c["id"]))
            mes_sujets = [f"tontinet/{tid}/membres/{mid}", f"tontinet/{tid}/membres/{mid}/mon-tour",
                          f"tontinet/{tid}/tours/+/beneficiaire"]
            courant = machine.tour_courant(tid)
            sujets += mes_sujets
            tontines.append({
                "id": tid, "nom": t["nom"], "montant": t["montant"], "nb_membres": t["nb_membres"],
                "frequence": t["frequence"], "phase": t["phase"], "membre": mid,
                "mon_nom": noms.get(mid, mid),
                "mon_tour": t["ordre"].index(mid) + 1 if mid in t["ordre"] else None,
                "tour_courant": courant,
                # Avancement du tour en cours (agrégé : aucun nom, aucun montant individuel).
                "payes_tour_courant": len(reg.membres_payes(tid, courant)) if courant else 0,
                "solde_tour_courant": reg.solde(tid, courant) if courant else 0,
                "mes_infos": {"prenom": a_moi.prenom, "nom": a_moi.nom, "quartier": a_moi.quartier,
                              "profession": a_moi.profession, "age": a_moi.age,
                              "telephone": masquer_telephone(a_moi.telephone), "npi": masquer_npi(a_moi.npi)},
                "tours": tours, "cotisations": cotisations, "sujets": mes_sujets,
            })
        utilisateur, mot_de_passe = auth.acces_mqtt(s.membre)
        rep.notifieur.autoriser_membre(utilisateur, mot_de_passe, sujets)
        return {"telephone": masquer_telephone(s.membre), "tontines": tontines,
                "mqtt": {"utilisateur": utilisateur, "mot_de_passe": mot_de_passe, "port": 8883,
                         "sujets": sujets},
                "replique": rep.id}

    return app


# Champs d'une fiche, avec le nom montré au membre quand ils changent.
CHAMPS_FICHE = (("nom", "nom"), ("prenom", "prénom"), ("age", "âge"), ("telephone", "téléphone"),
                ("npi", "NPI"), ("quartier", "quartier"), ("profession", "profession"))

# Routes permises à une session du portail membre.
ROUTES_MEMBRE = ("/membre/moi", "/compte/mot-de-passe", "/deconnexion")


def horloge_murale() -> str:
    import datetime
    return datetime.datetime.now().isoformat(timespec="seconds")
