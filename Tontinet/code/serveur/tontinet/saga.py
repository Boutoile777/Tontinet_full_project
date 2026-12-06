"""Saga du versement d'un tour (RG5) — module 4, leçon 4.3.1, et TD4.

Exécutée par le leader Raft seul. Chaque étape est d'abord inscrite dans le
journal Raft (donc connue d'une majorité) ; l'appel au prestataire porte une
clé d'idempotence. Si le leader tombe, le nouveau leader lit l'étape atteinte
dans sa machine à états et reprend avec les mêmes clés : rien n'est payé deux
fois.

  T1  marquer le tour « versement en cours »      (Raft)   C1 : rouvrir le tour
  T2  déposer les espèces collectées sur la caisse (prestataire, clé {t}-{n}-depot)
      — hypothèse : le collecteur a remis les billets ; le dépôt est simulé
  T3  virer la cagnotte au bénéficiaire           (prestataire, clé {t}-{n}-virement)
  T4  marquer le tour « versé », notifier         (Raft)

Si le virement T3 est refusé (portefeuille bloqué…), on exécute
C1 : le tour redevient ouvert et le versement est retenté plus tard, avec un
recul exponentiel. Le dépôt T2 n'est pas compensé : l'argent reste dans la
caisse et, à la reprise, la même clé empêche un second dépôt.
"""
from __future__ import annotations

import asyncio
import logging
import time

from .domaine.machine import EN_COURS, LANCEE, OUVERT, VERSE
from .domaine.modeles import ErreurMetier
from .paiement import ErreurDefinitive, ErreurTransitoire

log = logging.getLogger("saga")


class ServiceVersement:
    def __init__(self, noeud, registre, paiement, notifieur, periode: float = 1.0):
        self.noeud = noeud
        self.registre = registre
        self.paiement = paiement
        self.notifieur = notifieur
        self.periode = periode
        self._signal = asyncio.Event()
        self._tache: asyncio.Task | None = None
        self._notifies: set[tuple] = set()  # (tontine, tour) versé, ou (tontine, tour, "tour") annoncé
        self._prochain_essai: dict[tuple[str, int], float] = {}

    async def demarrer(self):
        self._tache = asyncio.create_task(self._boucle())

    async def arreter(self):
        if self._tache:
            self._tache.cancel()
            await asyncio.gather(self._tache, return_exceptions=True)

    def reveiller(self):
        self._signal.set()

    async def _boucle(self):
        while True:
            self._signal.clear()
            if self.noeud.role == "LEADER":
                try:
                    await self.verifier()
                except Exception:  # la boucle ne doit jamais mourir
                    log.exception("erreur dans la saga")
            try:
                await asyncio.wait_for(self._signal.wait(), timeout=self.periode)
            except asyncio.TimeoutError:
                pass

    async def verifier(self):
        machine = self.noeud.machine
        for tid in list(machine.tontines):
            t = machine.tontines[tid]
            self._notifier_verses(tid, t)
            if t["phase"] != LANCEE:
                continue
            n = machine.tour_courant(tid)
            tour = t["tours"][str(n)]
            if tour["etat"] == OUVERT and self.registre.tour_complet(tid, n):
                if time.monotonic() < self._prochain_essai.get((tid, n), 0):
                    continue
                await self._demarrer(tid, n, tour)
            if tour["etat"] == EN_COURS:
                await self._poursuivre(tid, n, tour)

    async def _demarrer(self, tid: str, n: int, tour: dict):
        montant = self.registre.solde(tid, n)
        try:
            await self.noeud.soumettre({
                "op": "debut_versement", "tontine": tid, "tour": n,
                "beneficiaire": tour["beneficiaire"], "montant": montant,
            }, relais=False)
            log.info("T1 %s tour %d : versement de %d F à %s engagé", tid, n, montant, tour["beneficiaire"])
        except ErreurMetier as e:
            # 409 = déjà engagé (vérification déclenchée deux fois) : c'est voulu.
            log.info("T1 %s tour %d refusé : %s", tid, n, e.message)

    async def _poursuivre(self, tid: str, n: int, tour: dict):
        try:
            if tour["etape"] == "T1":
                r = await self.paiement.deposer_especes(f"{tid}-{n}-depot", tid, tour["montant"])
                await self.noeud.soumettre({"op": "etape_versement", "tontine": tid, "tour": n,
                                            "etape": "T2", "reference": r.get("reference", "")}, relais=False)
                log.info("T2 %s tour %d : %d F d'espèces déposés sur la caisse", tid, n, tour["montant"])
            if tour["etape"] == "T2":
                try:
                    r = await self.paiement.virer(f"{tid}-{n}-virement", tid, tour["beneficiaire"], tour["montant"])
                except ErreurDefinitive as e:
                    await self._compenser(tid, n, tour, str(e))
                    return
                await self.noeud.soumettre({"op": "etape_versement", "tontine": tid, "tour": n,
                                            "etape": "T3", "reference": r.get("reference", "")}, relais=False)
                log.info("T3 %s tour %d : %d F virés à %s", tid, n, tour["montant"], tour["beneficiaire"])
            if tour["etape"] == "T3":
                await self.noeud.soumettre({"op": "fin_versement", "tontine": tid, "tour": n}, relais=False)
                log.info("T4 %s tour %d : VERSÉ", tid, n)
                self._notifier_verses(tid, self.noeud.machine.tontines[tid])
        except ErreurTransitoire as e:
            log.warning("saga %s tour %d en attente (%s) : nouvel essai plus tard", tid, n, e)
        except ErreurMetier as e:
            log.warning("saga %s tour %d : %s", tid, n, e.message)

    async def _compenser(self, tid: str, n: int, tour: dict, raison: str):
        await self.noeud.soumettre({"op": "echec_versement", "tontine": tid, "tour": n, "raison": raison},
                                   relais=False)
        attente = min(60.0, 2.0 * 2 ** tour["echecs"])
        self._prochain_essai[(tid, n)] = time.monotonic() + attente
        log.warning("C1 %s tour %d : virement refusé (%s), tour rouvert, nouvel essai dans %.0f s",
                    tid, n, raison, attente)

    def _notifier_verses(self, tid: str, t: dict):
        """Publie (message retenu) le bénéficiaire de chaque tour versé.

        Un nouveau leader republie tout : sans danger, le message est retenu et
        porte un id_evenement stable.
        """
        for cle, tour in t.get("tours", {}).items():
            n = int(cle)
            if tour["etat"] == VERSE and (tid, n) not in self._notifies:
                self.notifieur.beneficiaire_designe(tid, n, tour["beneficiaire"], tour.get("montant", 0))
                self._notifies.add((tid, n))
        # Début d'un tour : « c'est votre tour » au bénéficiaire (message retenu).
        if t.get("phase") == "LANCEE":
            ouverts = [int(c) for c, x in t["tours"].items() if x["etat"] != VERSE]
            if ouverts:
                n = min(ouverts)
                if (tid, n, "tour") not in self._notifies:
                    tour = t["tours"][str(n)]
                    self.notifieur.votre_tour(tid, n, tour["beneficiaire"], t["montant"] * t["nb_membres"])
                    self._notifies.add((tid, n, "tour"))
