"""CRDT à base d'états de TontiNet — module 4, leçon 4.2.2.

  GSet         les cotisations : on ne fait qu'ajouter, jamais modifier.
  RegistresMV  les fiches des membres : modifiables, conflits détectés par
               versions vectorielles (module 3, leçon 3.1.3).

-------------------------------------------------------------------- G-Set

Opération : ajouter. Fusion : union. La fusion est
  - commutative  : fusion(a, b) == fusion(b, a)
  - associative  : fusion(fusion(a, b), c) == fusion(a, fusion(b, c))
  - idempotente  : fusion(a, a) == a
donc toutes les répliques qui ont reçu (directement ou non) les états des
autres sont identiques : convergence forte à terme (RG4).

Cas pathologique : deux éléments de même clé mais de contenu différent (un
client défectueux qui réutilise un identifiant). Pour garder une fusion
déterministe, on conserve partout le même : celui dont la représentation est
la plus petite dans l'ordre lexicographique. Le conflit est mémorisé (en
mémoire seulement : c'est une erreur de client, pas un cas métier).
"""
from __future__ import annotations

import json
from typing import Generic, Iterable, Iterator, TypeVar

from . import horloge

T = TypeVar("T")


def _rang(element) -> str:
    return json.dumps(element.vers_dict(), sort_keys=True)


class GSet(Generic[T]):
    def __init__(self, elements: Iterable[T] = ()):
        self._elements: dict[str, T] = {}
        self.conflits: set[str] = set()
        for e in elements:
            self.ajouter(e)

    def _integrer(self, element: T) -> str:
        """Ajoute l'élément ; renvoie "nouveau", "doublon" ou "remplace" (conflit gagné)."""
        cle = element.cle
        actuel = self._elements.get(cle)
        if actuel is None:
            self._elements[cle] = element
            return "nouveau"
        if actuel.meme_contenu(element):
            return "doublon"
        self.conflits.add(cle)
        if _rang(element) < _rang(actuel):
            self._elements[cle] = element
            return "remplace"
        return "doublon"

    def ajouter(self, element: T) -> bool:
        """Ajoute l'élément. Renvoie True s'il était nouveau (False = doublon)."""
        return self._integrer(element) == "nouveau"

    def fusionner(self, autre: Iterable[T]) -> list[T]:
        """Union avec un autre état. Renvoie les éléments qui ont changé chez nous
        (nouveaux, ou gagnants d'un conflit) : ce sont eux qu'il faut écrire sur disque."""
        return [e for e in autre if self._integrer(e) != "doublon"]

    def get(self, cle: str) -> T | None:
        return self._elements.get(cle)

    def __contains__(self, cle: str) -> bool:
        return cle in self._elements

    def __iter__(self) -> Iterator[T]:
        return iter(self._elements.values())

    def __len__(self) -> int:
        return len(self._elements)

    def etat(self) -> frozenset:
        """Vue comparable de l'état (pour les tests de convergence)."""
        return frozenset(_rang(e) for e in self._elements.values())


class RegistresMV(Generic[T]):
    """Un registre multi-valeurs (MV-Register) par clé.

    Chaque élément est une VERSION d'une donnée, avec un attribut `version`
    (version vectorielle) et une méthode `valeurs()`. Pour chaque clé, on garde
    les versions maximales, c'est-à-dire celles qu'aucune autre ne domine :

      - si une version reçue succède à une version connue (A → B), B remplace A :
        l'auteur de B avait vu A, c'est une modification ordinaire ;
      - si elle la précède (B → A), elle est obsolète et ignorée ;
      - si elles sont concurrentes (A ∥ B), on GARDE LES DEUX : deux collecteurs
        ont modifié la fiche sans se voir. Rien n'est perdu ; le conflit est
        visible et l'organisatrice le règle en écrivant une version qui succède
        aux deux (son contexte est la fusion de leurs vecteurs).

    L'état d'une clé est l'ensemble des éléments maximaux de toutes les versions
    reçues. La fusion est donc commutative, associative et idempotente, comme
    pour le G-Set : toutes les répliques convergent vers les mêmes versions.
    Comme le conflit fait partie de l'état, il est répliqué et persisté avec lui.
    """

    def __init__(self, elements: Iterable[T] = ()):
        self._versions: dict[str, frozenset[T]] = {}
        for e in elements:
            self.integrer(e)

    def integrer(self, element: T) -> str:
        """Renvoie "nouvelle", "doublon" (déjà présente) ou "obsolete" (dominée)."""
        actuelles = self._versions.get(element.cle, frozenset())
        if element in actuelles:
            return "doublon"
        if any(horloge.comparer(element.version, a.version) == horloge.AVANT for a in actuelles):
            return "obsolete"
        # On retire les versions que la nouvelle remplace ; les concurrentes
        # (et, par prudence, celles de même vecteur mais d'autre contenu) restent.
        gardees = {a for a in actuelles if horloge.comparer(a.version, element.version) != horloge.AVANT}
        self._versions[element.cle] = frozenset(gardees | {element})
        return "nouvelle"

    def fusionner(self, autre: Iterable[T]) -> set[str]:
        """Intègre des versions distantes. Renvoie les clés modifiées (à écrire sur disque)."""
        return {e.cle for e in autre if self.integrer(e) == "nouvelle"}

    # ------------------------------------------------------------ lectures
    def versions(self, cle: str) -> list[T]:
        """Versions actuelles d'une clé, dans un ordre déterministe."""
        return sorted(self._versions.get(cle, ()), key=_rang)

    def en_conflit(self, cle: str) -> bool:
        """Plusieurs versions concurrentes aux valeurs DIFFÉRENTES."""
        return len({v.valeurs() for v in self._versions.get(cle, ())}) > 1

    def contexte(self, cle: str) -> horloge.Version:
        """Vecteur à renvoyer avec la prochaine modification : il succède à toutes les versions actuelles."""
        return horloge.fusionner(*(v.version for v in self._versions.get(cle, ())))

    def valeur(self, cle: str) -> T | None:
        """Une version représentative, la même sur toutes les répliques (à afficher avec `en_conflit`)."""
        v = self.versions(cle)
        return v[0] if v else None

    def cles(self) -> list[str]:
        return list(self._versions)

    def __contains__(self, cle: str) -> bool:
        return cle in self._versions

    def __iter__(self) -> Iterator[T]:
        for vs in self._versions.values():
            yield from vs

    def __len__(self) -> int:
        return len(self._versions)

    def etat(self) -> frozenset:
        """Vue comparable de l'état (pour les tests de convergence)."""
        return frozenset(_rang(e) for e in self)
