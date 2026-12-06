"""Objets du domaine TontiNet.

Les objets répliqués par CRDT (Cotisation, Adhesion) sont immuables : on ne
les modifie jamais, on en ajoute.
  - Une cotisation ne change jamais : G-Set, fusion par simple union.
  - La fiche d'un membre peut être modifiée (changement de numéro…) : chaque
    modification est une nouvelle version, étiquetée par une version
    vectorielle (registre multi-valeurs).
"""
from __future__ import annotations

from dataclasses import asdict, dataclass, fields

from .horloge import Version, en_dict, normaliser


class ErreurMetier(Exception):
    """Refus d'une opération pour une raison métier.

    `code` reprend le code HTTP qui sera renvoyé au client :
    404 inconnu, 409 conflit avec l'état, 422 données invalides, 503 réessayer.
    """

    def __init__(self, code: int, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


@dataclass(frozen=True)
class Cotisation:
    """Une cotisation payée en espèces à un collecteur (RG2)."""
    id: str
    tontine: str
    tour: int
    membre: str
    montant: int
    collecteur: str = ""
    cree_le: str = ""

    @property
    def cle(self) -> str:
        return self.id

    def vers_dict(self) -> dict:
        return asdict(self)

    @classmethod
    def depuis_dict(cls, d: dict) -> "Cotisation":
        """Les champs inconnus (ex. « mode » d'une ancienne version) sont ignorés."""
        champs = {f.name for f in fields(cls)}
        return cls(**{k: v for k, v in d.items() if k in champs})

    def meme_contenu(self, autre: "Cotisation") -> bool:
        """Deux envois du même identifiant doivent porter le même contenu.

        `cree_le` est ignoré : c'est l'heure du téléphone, informative.
        """
        a, b = self.vers_dict(), autre.vers_dict()
        a.pop("cree_le"), b.pop("cree_le")
        return a == b


@dataclass(frozen=True)
class Adhesion:
    """Une VERSION de la fiche d'un membre (registre multi-valeurs, voir crdt.py).

    On ne modifie jamais une version : une modification crée une nouvelle
    version, dont la version vectorielle succède à celle que l'auteur avait lue.

    - `nom`, `prenom`, `age`, `telephone`, `collecteur` : les valeurs de la fiche
      (`age` = 0 : non renseigné) ;
      `collecteur` est le collecteur qui suit ce membre (un attribut) ;
    - `auteur` : qui a écrit cette version (un collecteur, l'organisatrice) ;
      c'est sa composante qui est incrémentée dans `version` ;
    - `version` : version vectorielle (voir horloge.py).
    """
    tontine: str
    membre: str
    nom: str
    telephone: str
    collecteur: str = ""
    auteur: str = ""
    version: Version = ()
    prenom: str = ""
    age: int = 0
    npi: str = ""          # Numéro Personnel d'Identification (10 chiffres), donnée sensible (RG7)
    quartier: str = ""
    profession: str = ""

    @property
    def cle(self) -> str:
        return f"{self.tontine}/{self.membre}"

    def valeurs(self) -> tuple:
        """Ce que voit l'utilisateur. Deux versions concurrentes aux mêmes valeurs ne sont pas en conflit."""
        return (self.nom, self.prenom, self.age, self.telephone, self.collecteur,
                self.npi, self.quartier, self.profession)

    def vers_dict(self) -> dict:
        d = asdict(self)
        d["version"] = en_dict(self.version)
        return d

    @classmethod
    def depuis_dict(cls, d: dict) -> "Adhesion":
        """Les champs inconnus sont ignorés ; une fiche d'une version antérieure
        (sans `version`) reçoit le vecteur vide, que toute modification domine."""
        champs = {f.name for f in fields(cls)}
        d = {k: v for k, v in d.items() if k in champs}
        d["version"] = normaliser(d.get("version"))
        return cls(**d)


@dataclass(frozen=True)
class Signalement:
    """Un problème signalé par un collecteur à l'organisatrice (conflit sur une
    fiche, erreur de saisie…). C'est l'organisatrice qui tranche ; le collecteur
    ne fait que la prévenir.

    Comme une cotisation : identifiant créé sur le téléphone, jamais modifié,
    rangé dans un G-Set (envoi répété sans doublon, convergence par anti-entropie).
    """
    id: str
    tontine: str
    collecteur: str
    message: str
    membre: str = ""      # membre concerné, s'il y en a un
    cree_le: str = ""     # heure du téléphone, informative

    @property
    def cle(self) -> str:
        return self.id

    def vers_dict(self) -> dict:
        return asdict(self)

    @classmethod
    def depuis_dict(cls, d: dict) -> "Signalement":
        champs = {f.name for f in fields(cls)}
        return cls(**{k: v for k, v in d.items() if k in champs})

    def meme_contenu(self, autre: "Signalement") -> bool:
        a, b = self.vers_dict(), autre.vers_dict()
        a.pop("cree_le"), b.pop("cree_le")
        return a == b


@dataclass(frozen=True)
class Engagement:
    """Le membre a lu le règlement de la tontine et l'a signé, à l'inscription.

    Jamais modifié : un G-Set, comme les cotisations. On garde la version du
    règlement et son empreinte SHA-256 (preuve du texte exact lu), la signature
    (image PNG en base64, tracée sur le téléphone) et qui l'a recueillie.
    """
    id: str
    tontine: str
    membre: str
    reglement_version: str
    reglement_empreinte: str
    signature_png: str
    collecteur: str = ""
    signe_le: str = ""

    @property
    def cle(self) -> str:
        return self.id

    def vers_dict(self) -> dict:
        return asdict(self)

    @classmethod
    def depuis_dict(cls, d: dict) -> "Engagement":
        champs = {f.name for f in fields(cls)}
        return cls(**{k: v for k, v in d.items() if k in champs})

    def meme_contenu(self, autre: "Engagement") -> bool:
        return self.vers_dict() == autre.vers_dict()


def masquer_npi(npi: str) -> str:
    """RG7 : seuls les 3 derniers chiffres du NPI sont montrés."""
    return "" if not npi else "*" * max(0, len(npi) - 3) + npi[-3:]


def masquer_telephone(numero: str) -> str:
    """RG7 : on n'expose jamais un numéro complet dans les lectures publiques."""
    if len(numero) <= 4:
        return "****"
    return "*" * (len(numero) - 4) + numero[-4:]
