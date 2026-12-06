"""Persistance locale d'une réplique (SQLite).

Ce qui doit survivre à un redémarrage :
  - les éléments des CRDT (sinon la réplique repart vide ; elle les
    récupérerait par anti-entropie, mais autant ne pas tout retransférer) :
    cotisations, et versions des fiches de membres (plusieurs par membre en
    cas de conflit : le conflit survit donc au redémarrage) ;
  - l'état Raft durable : terme courant, vote, journal. Raft exige qu'ils
    soient écrits sur disque AVANT de répondre à un vote ou à un ajout, sinon
    un serveur qui redémarre pourrait voter deux fois dans le même mandat.
"""
from __future__ import annotations

import json
import os
import sqlite3

from .domaine.modeles import Adhesion, Cotisation, Engagement, Signalement

_TABLES = {"cotisation": Cotisation, "signalement": Signalement, "engagement": Engagement}


class Stockage:
    def __init__(self, chemin: str):
        if chemin != ":memory:":
            os.makedirs(os.path.dirname(os.path.abspath(chemin)), exist_ok=True)
        self.db = sqlite3.connect(chemin, isolation_level=None)  # autocommit
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.execute("PRAGMA synchronous=FULL")
        for table in _TABLES:
            self.db.execute(f"CREATE TABLE IF NOT EXISTS {table} (cle TEXT PRIMARY KEY, json TEXT NOT NULL)")
        # Ancienne table des membres (une seule fiche, sans version) : relue seulement.
        self.db.execute("CREATE TABLE IF NOT EXISTS adhesion (cle TEXT PRIMARY KEY, json TEXT NOT NULL)")
        # Versions actuelles de chaque fiche de membre (plusieurs si conflit).
        self.db.execute(
            "CREATE TABLE IF NOT EXISTS adhesion_version (cle TEXT NOT NULL, json TEXT NOT NULL, PRIMARY KEY (cle, json))"
        )
        self.db.execute("CREATE TABLE IF NOT EXISTS raft_meta (cle TEXT PRIMARY KEY, valeur TEXT)")
        self.db.execute(
            "CREATE TABLE IF NOT EXISTS raft_journal (indice INTEGER PRIMARY KEY, terme INTEGER NOT NULL, commande TEXT NOT NULL)"
        )

    # ------------------------------------------------------------ CRDT
    def sauver_elements(self, table: str, elements) -> None:
        rows = [(e.cle, json.dumps(e.vers_dict(), sort_keys=True)) for e in elements]
        if rows:
            # INSERT OR REPLACE : en cas de conflit de contenu, le G-Set a déjà
            # choisi l'élément gagnant de façon déterministe.
            self.db.executemany(f"INSERT OR REPLACE INTO {table} VALUES (?, ?)", rows)

    def charger_elements(self, table: str) -> list:
        # depuis_dict ignore les champs inconnus (ex. « mode » d'une ancienne
        # version) : une base écrite par une version précédente reste lisible.
        classe = _TABLES[table]
        return [classe.depuis_dict(json.loads(j)) for (j,) in self.db.execute(f"SELECT json FROM {table}")]

    def charger_adhesions(self) -> list[Adhesion]:
        """Toutes les versions de fiches. Les fiches de l'ancienne table n'ont pas
        de version (vecteur vide) : la première modification les remplace."""
        lignes = list(self.db.execute("SELECT json FROM adhesion"))
        lignes += list(self.db.execute("SELECT json FROM adhesion_version"))
        return [Adhesion.depuis_dict(json.loads(j)) for (j,) in lignes]

    def remplacer_adhesions(self, cle: str, versions: list[Adhesion]) -> None:
        """Écrit les versions actuelles d'une fiche (celles qui ont été remplacées disparaissent)."""
        self.db.execute("BEGIN")
        self.db.execute("DELETE FROM adhesion_version WHERE cle = ?", (cle,))
        self.db.executemany(
            "INSERT INTO adhesion_version VALUES (?, ?)",
            [(cle, json.dumps(v.vers_dict(), sort_keys=True)) for v in versions],
        )
        self.db.execute("COMMIT")

    # ------------------------------------------------------------ Raft
    def charger_meta(self) -> tuple[int, str | None]:
        meta = dict(self.db.execute("SELECT cle, valeur FROM raft_meta"))
        return int(meta.get("terme", 0)), meta.get("vote") or None

    def sauver_meta(self, terme: int, vote: str | None) -> None:
        self.db.execute("BEGIN")
        self.db.execute("INSERT OR REPLACE INTO raft_meta VALUES ('terme', ?)", (str(terme),))
        self.db.execute("INSERT OR REPLACE INTO raft_meta VALUES ('vote', ?)", (vote or "",))
        self.db.execute("COMMIT")

    def charger_journal(self) -> list[tuple[int, str]]:
        return [(t, c) for t, c in self.db.execute("SELECT terme, commande FROM raft_journal ORDER BY indice")]

    def tronquer_et_ajouter(self, depuis: int, entrees: list[tuple[int, str]]) -> None:
        """Supprime les entrées d'indice >= depuis, puis ajoute `entrees` à partir de `depuis`."""
        self.db.execute("BEGIN")
        self.db.execute("DELETE FROM raft_journal WHERE indice >= ?", (depuis,))
        self.db.executemany(
            "INSERT INTO raft_journal VALUES (?, ?, ?)",
            [(depuis + i, t, c) for i, (t, c) in enumerate(entrees)],
        )
        self.db.execute("COMMIT")
