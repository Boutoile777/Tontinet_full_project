"""Versions vectorielles (horloges vectorielles par donnée) — module 3, leçon 3.1.3.

Une version vectorielle associe à chaque écrivain le nombre d'écritures de
cette donnée qu'il a faites, ou dont il avait connaissance. Exemple :
{"koffi": 2, "yao": 1}. Pour deux versions A et B :

  A ≤ B  ⟺  pour tout écrivain e : A[e] ≤ B[e]
  A → B  (A s'est produite avant B)  ⟺  A ≤ B et A ≠ B
  A ∥ B  (concurrentes)              ⟺  ni A ≤ B, ni B ≤ A

Seules les horloges vectorielles détectent la concurrence : avec Lamport,
L(a) < L(b) n'implique pas a → b (leçon 3.1.2).

Taille : un vecteur indexé par les 3 000 téléphones serait trop coûteux
(activité 3.3). On fait comme le cours le recommande : un vecteur PAR DONNÉE,
qui ne contient que les écrivains qui ont réellement écrit cette donnée
(en pratique un à trois collecteurs par membre).

Représentation : tuple trié de couples (écrivain, compteur), sans composante
nulle. Il est immuable et hachable, donc utilisable dans un objet gelé.
"""
from __future__ import annotations

from typing import Iterable, Mapping

Version = tuple[tuple[str, int], ...]

AVANT, APRES, EGALES, CONCURRENTES = "avant", "apres", "egales", "concurrentes"


def normaliser(v: Mapping[str, int] | Iterable[tuple[str, int]] | None) -> Version:
    """Dictionnaire ou couples -> forme canonique (triée, sans zéro)."""
    if v is None:
        return ()
    couples = v.items() if isinstance(v, Mapping) else v
    return tuple(sorted((str(e), int(n)) for e, n in couples if int(n) > 0))


def en_dict(v: Version) -> dict[str, int]:
    return dict(v)


def inferieure_ou_egale(a: Version, b: Version) -> bool:
    db = dict(b)
    return all(n <= db.get(e, 0) for e, n in a)


def comparer(a: Version, b: Version) -> str:
    """Relation entre deux versions : AVANT (a → b), APRES (b → a), EGALES ou CONCURRENTES."""
    a_le_b, b_le_a = inferieure_ou_egale(a, b), inferieure_ou_egale(b, a)
    if a_le_b and b_le_a:
        return EGALES
    if a_le_b:
        return AVANT
    if b_le_a:
        return APRES
    return CONCURRENTES


def fusionner(*versions: Version) -> Version:
    """Maximum composante par composante : la plus petite version qui succède à toutes."""
    m: dict[str, int] = {}
    for v in versions:
        for e, n in v:
            m[e] = max(m.get(e, 0), n)
    return normaliser(m)


def incrementer(v: Version, ecrivain: str) -> Version:
    """Nouvelle écriture de `ecrivain`, qui avait connaissance de `v`."""
    d = dict(v)
    d[ecrivain] = d.get(ecrivain, 0) + 1
    return normaliser(d)
