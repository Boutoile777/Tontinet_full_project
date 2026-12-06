"""Authentification du collecteur (module 5, leçon 5.4.1, TP7).

- Mot de passe : jamais conservé ; seule son empreinte scrypt (sel aléatoire)
  entre dans le journal Raft, donc sur les trois répliques.
- Jetons signés (HMAC-SHA256, secret partagé par les répliques) :
    * jeton d'accès, court (15 min), joint à chaque requête
      (`Authorization: Bearer …`) ;
    * jeton de rafraîchissement, long (30 jours), qui sert seulement à obtenir
      un nouveau jeton d'accès. Le collecteur peut ainsi rester hors ligne
      plusieurs jours puis synchroniser sans ressaisir son mot de passe.
- Révocation : chaque compte a une `generation`, recopiée dans ses jetons.
  Déconnexion ou changement de mot de passe -> generation + 1 (via Raft) :
  tous les jetons déjà remis deviennent invalides, sur toutes les répliques.
- L'organisatrice (une seule pour tout le projet) a deux accès :
    * une clé (`X-Cle-Organisatrice`, variable CLE_ORGANISATRICE) pour l'outil
      en ligne de commande ;
    * un mot de passe (variable MOT_DE_PASSE_ORGANISATRICE) pour le tableau de
      bord web : il donne un jeton d'accès de 8 h, sans rafraîchissement. Pas de
      compte dans Raft : le jeton porte une empreinte du mot de passe, donc
      changer le mot de passe révoque tous les jetons déjà remis.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import secrets
import time
from dataclasses import dataclass

from .domaine.modeles import ErreurMetier

DUREE_ACCES = 15 * 60
DUREE_RAFRAICHISSEMENT = 30 * 24 * 3600
_N, _R, _P = 2**14, 8, 1


# ------------------------------------------------------------ mots de passe
def hacher(mot_de_passe: str) -> str:
    sel = secrets.token_bytes(16)
    h = hashlib.scrypt(mot_de_passe.encode(), salt=sel, n=_N, r=_R, p=_P)
    return f"scrypt${sel.hex()}${h.hex()}"


def verifier(mot_de_passe: str, empreinte: str) -> bool:
    try:
        _, sel, attendu = empreinte.split("$")
    except ValueError:
        return False
    h = hashlib.scrypt(mot_de_passe.encode(), salt=bytes.fromhex(sel), n=_N, r=_R, p=_P)
    return hmac.compare_digest(h.hex(), attendu)


# Empreinte de référence : on vérifie même pour un identifiant inconnu, pour que
# la durée de réponse ne révèle pas quels comptes existent.
_LEURRE = hacher(secrets.token_hex(8))


# ------------------------------------------------------------ jetons
def _b64(o: bytes) -> str:
    return base64.urlsafe_b64encode(o).rstrip(b"=").decode()


def _deb64(s: str) -> bytes:
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))


PREFIXE_MEMBRE = "membre:"
ORGANISATRICE = "organisatrice"  # sujet des jetons du tableau de bord
DUREE_ORGANISATRICE = 8 * 3600


def telephone_normalise(numero: str) -> str:
    """Le téléphone sert d'identifiant au membre : seuls les chiffres comptent."""
    return "".join(ch for ch in numero if ch.isdigit())


@dataclass
class Session:
    collecteur: str = ""
    organisatrice: bool = False
    provisoire: bool = False
    membre: str = ""          # téléphone normalisé, pour une session du portail membre

    @property
    def compte(self) -> str:
        """Identifiant du compte (collecteur ou membre) dans la machine à états."""
        return PREFIXE_MEMBRE + self.membre if self.membre else self.collecteur


class Authentification:
    def __init__(self, secret: str, cle_organisatrice: str, machine, mot_de_passe_organisatrice: str = ""):
        if not secret or not cle_organisatrice:
            raise ValueError("SECRET_JETONS et CLE_ORGANISATRICE sont obligatoires")
        self._secret = secret.encode()
        self._cle = cle_organisatrice
        self._mdp_organisatrice = mot_de_passe_organisatrice
        # « Génération » des jetons de l'organisatrice : dérivée du mot de passe.
        self._gen_organisatrice = hmac.new(self._secret, f"organisatrice:{mot_de_passe_organisatrice}".encode(),
                                           hashlib.sha256).hexdigest()[:16]
        self.machine = machine
        self._echecs: dict[str, list[float]] = {}

    @classmethod
    def depuis_env(cls, machine) -> "Authentification":
        return cls(os.environ.get("SECRET_JETONS", ""), os.environ.get("CLE_ORGANISATRICE", ""), machine,
                   os.environ.get("MOT_DE_PASSE_ORGANISATRICE", ""))

    # -------------------------------------------- émission / lecture
    def emettre(self, collecteur: str, type_: str, maintenant: float | None = None) -> str:
        compte = self.machine.compte(collecteur)
        t = maintenant or time.time()
        duree = DUREE_ACCES if type_ == "acces" else DUREE_RAFRAICHISSEMENT
        return self._signer({"sub": collecteur, "typ": type_, "gen": compte["generation"],
                             "prov": compte["provisoire"], "exp": int(t + duree)})

    def _signer(self, charge: dict) -> str:
        corps = _b64(json.dumps(charge, separators=(",", ":")).encode())
        return f"{corps}.{_b64(hmac.new(self._secret, corps.encode(), hashlib.sha256).digest())}"

    def connexion_organisatrice(self, mot_de_passe: str) -> dict:
        """Mot de passe du tableau de bord -> jeton d'accès de 8 h."""
        self.limiter(ORGANISATRICE)
        if not self._mdp_organisatrice or not hmac.compare_digest(mot_de_passe.encode(),
                                                                  self._mdp_organisatrice.encode()):
            self.echec(ORGANISATRICE)
            raise ErreurMetier(401, "mot de passe incorrect")
        self._echecs.pop(ORGANISATRICE, None)
        jeton = self._signer({"sub": ORGANISATRICE, "typ": "acces", "gen": self._gen_organisatrice,
                              "exp": int(time.time() + DUREE_ORGANISATRICE)})
        return {"acces": jeton, "expire_dans": DUREE_ORGANISATRICE}

    def lire(self, jeton: str, type_: str) -> dict:
        try:
            corps, signature = jeton.split(".")
            attendu = _b64(hmac.new(self._secret, corps.encode(), hashlib.sha256).digest())
            if not hmac.compare_digest(signature, attendu):
                raise ValueError
            charge = json.loads(_deb64(corps))
        except (ValueError, json.JSONDecodeError):
            raise ErreurMetier(401, "jeton invalide") from None
        if charge.get("typ") != type_:
            raise ErreurMetier(401, "type de jeton inattendu")
        if charge["exp"] < time.time():
            raise ErreurMetier(401, "jeton expiré")
        if charge["sub"] == ORGANISATRICE:
            if charge["gen"] != self._gen_organisatrice:
                raise ErreurMetier(401, "session révoquée : se reconnecter")
            return charge
        compte = self.machine.comptes.get(charge["sub"])
        if compte is None or compte["generation"] != charge["gen"]:
            raise ErreurMetier(401, "session révoquée : se reconnecter")
        return charge

    def jetons(self, collecteur: str) -> dict:
        c = self.machine.compte(collecteur)
        return {
            "acces": self.emettre(collecteur, "acces"),
            "rafraichissement": self.emettre(collecteur, "rafraichissement"),
            "expire_dans": DUREE_ACCES,
            "doit_changer": c["provisoire"],
            "collecteur": self.machine.compte_public(collecteur),
        }

    # -------------------------------------------- connexion
    def en_retard_pour(self, entetes) -> bool:
        """Le jeton présenté annonce-t-il un compte plus récent que celui connu ici ?

        Cas d'une réplique suiveuse qui n'a pas encore appliqué un changement de
        mot de passe validé par Raft : elle doit rattraper avant de juger.
        """
        return self.en_retard_pour_jeton(entetes.get("authorization", "")[7:])

    def en_retard_pour_jeton(self, jeton: str) -> bool:
        """Même question pour un jeton brut (jeton de rafraîchissement)."""
        try:
            charge = json.loads(_deb64(jeton.strip().split(".")[0]))
            if charge["sub"] == ORGANISATRICE:
                return False  # pas de compte dans Raft : rien à rattraper
            compte = self.machine.comptes.get(charge["sub"])
            return compte is None or compte["generation"] < charge["gen"]
        except (ValueError, KeyError, IndexError, json.JSONDecodeError):
            return False

    def limiter(self, identifiant: str):
        """429 après 5 échecs en 5 minutes (connexion ou activation)."""
        maintenant = time.monotonic()
        recents = [t for t in self._echecs.get(identifiant, []) if maintenant - t < 300]
        self._echecs[identifiant] = recents
        if len(recents) >= 5:
            raise ErreurMetier(429, "trop d'essais : réessayer dans quelques minutes")

    def echec(self, identifiant: str):
        self._echecs.setdefault(identifiant, []).append(time.monotonic())

    def verifier_identifiants(self, identifiant: str, mot_de_passe: str, compter: bool = True) -> str:
        """Renvoie l'identifiant du collecteur, ou lève 401 / 429."""
        identifiant = identifiant.strip().lower()
        maintenant = time.monotonic()
        recents = [t for t in self._echecs.get(identifiant, []) if maintenant - t < 300]
        if len(recents) >= 5:
            raise ErreurMetier(429, "trop d'essais : réessayer dans quelques minutes")
        compte = self.machine.comptes.get(identifiant)
        if not verifier(mot_de_passe, compte["empreinte"] if compte else _LEURRE) or compte is None:
            if compter:
                self._echecs[identifiant] = recents + [maintenant]
            raise ErreurMetier(401, "e-mail ou mot de passe incorrect")
        self._echecs.pop(identifiant, None)
        return identifiant

    # -------------------------------------------- contrôle des requêtes
    def session(self, entetes) -> Session:
        cle = entetes.get("x-cle-organisatrice")
        if cle is not None:
            if hmac.compare_digest(cle, self._cle):
                return Session(organisatrice=True)
            raise ErreurMetier(401, "clé de l'organisatrice incorrecte")
        auth = entetes.get("authorization", "")
        if not auth.lower().startswith("bearer "):
            raise ErreurMetier(401, "authentification requise (Authorization: Bearer …)")
        charge = self.lire(auth[7:].strip(), "acces")
        if charge["sub"] == ORGANISATRICE:
            return Session(organisatrice=True)
        if charge["sub"].startswith(PREFIXE_MEMBRE):
            return Session(membre=charge["sub"][len(PREFIXE_MEMBRE):])
        return Session(collecteur=charge["sub"], provisoire=charge.get("prov", False))

    def acces_mqtt(self, telephone: str) -> tuple[str, str]:
        """Identifiants MQTT d'un membre. Le mot de passe dépend de la génération
        du compte : après une déconnexion ou un nouveau mot de passe, l'ancien
        ne permet plus de se connecter au courtier."""
        compte = self.machine.compte(PREFIXE_MEMBRE + telephone)
        utilisateur = f"membre-{telephone}"
        brut = hmac.new(self._secret, f"mqtt:{utilisateur}:{compte['generation']}".encode(), hashlib.sha256)
        return utilisateur, _b64(brut.digest())
