"""Anti-entropie : convergence des G-Set entre répliques (RG4).

Toutes les `periode` secondes, chaque réplique échange son état avec chacun de
ses pairs (push-pull) : elle envoie son état, le pair le fusionne et renvoie le
sien, qu'elle fusionne à son tour. Après une panne, une réplique qui revient
récupère ainsi tout ce qu'elle a manqué, sans procédure particulière.

En plus, chaque nouvelle écriture déclenche aussitôt un échange (`signaler`)
pour que la convergence prenne quelques millisecondes plutôt qu'une période.

Comme la fusion est idempotente, recevoir dix fois le même état ne change
rien : on peut réémettre sans crainte (au moins une fois + idempotence).
"""
from __future__ import annotations

import asyncio
import logging

import grpc

from .domaine.horloge import normaliser
from .domaine.modeles import Adhesion, Cotisation, Engagement, Signalement
from .domaine.registre import Registre
from .pb import tontinet_pb2 as pb
from .pb import tontinet_pb2_grpc as pb_grpc
from . import tls
from .raft import OPTIONS_CANAL

log = logging.getLogger("replication")


# ------------------------------------------------------------ conversions
def vers_pb(replique: str, etat: dict) -> pb.EtatCrdt:
    return pb.EtatCrdt(
        replique=replique,
        cotisations=[pb.Cotisation(**c.vers_dict()) for c in etat["cotisations"]],
        adhesions=[pb.Adhesion(**a.vers_dict()) for a in etat["adhesions"]],
        signalements=[pb.Signalement(**s.vers_dict()) for s in etat.get("signalements", ())],
        engagements=[pb.Engagement(**e.vers_dict()) for e in etat.get("engagements", ())],
    )


def depuis_pb(msg: pb.EtatCrdt) -> dict:
    return {
        "cotisations": [
            Cotisation(id=c.id, tontine=c.tontine, tour=c.tour, membre=c.membre, montant=c.montant,
                       collecteur=c.collecteur, cree_le=c.cree_le)
            for c in msg.cotisations
        ],
        "adhesions": [
            Adhesion(tontine=a.tontine, membre=a.membre, nom=a.nom, telephone=a.telephone,
                     collecteur=a.collecteur, auteur=a.auteur, version=normaliser(dict(a.version)),
                     prenom=a.prenom, age=a.age, npi=a.npi, quartier=a.quartier, profession=a.profession)
            for a in msg.adhesions
        ],
        "signalements": [
            Signalement(id=s.id, tontine=s.tontine, collecteur=s.collecteur, message=s.message,
                        membre=s.membre, cree_le=s.cree_le)
            for s in msg.signalements
        ],
        "engagements": [
            Engagement(id=e.id, tontine=e.tontine, membre=e.membre, reglement_version=e.reglement_version,
                       reglement_empreinte=e.reglement_empreinte, signature_png=e.signature_png,
                       collecteur=e.collecteur, signe_le=e.signe_le)
            for e in msg.engagements
        ],
    }


class Replicateur:
    def __init__(self, ident: str, pairs: dict[str, str], registre: Registre,
                 periode: float = 1.0, delai_rpc: float = 2.0):
        self.id = ident
        self.adresses_pairs = pairs
        self.registre = registre
        self.periode = periode
        self.delai_rpc = delai_rpc
        self.stubs: dict[str, pb_grpc.ReplicationStub] = {}
        self._canaux = []
        self._tache: asyncio.Task | None = None
        self._signal = asyncio.Event()
        self.joignables: dict[str, bool] = {p: False for p in pairs}

    async def demarrer(self):
        for pid, adresse in self.adresses_pairs.items():
            canal = tls.canal(adresse, OPTIONS_CANAL)  # TLS mutuel si configuré (RG7)
            self._canaux.append(canal)
            self.stubs[pid] = pb_grpc.ReplicationStub(canal)
        self._tache = asyncio.create_task(self._boucle())

    async def arreter(self):
        if self._tache:
            self._tache.cancel()
            await asyncio.gather(self._tache, return_exceptions=True)
        for canal in self._canaux:
            await canal.close()

    def signaler(self):
        """Une écriture locale vient d'avoir lieu : propager sans attendre la période."""
        self._signal.set()

    async def _boucle(self):
        while True:
            self._signal.clear()
            await self.synchroniser()
            try:
                await asyncio.wait_for(self._signal.wait(), timeout=self.periode)
            except asyncio.TimeoutError:
                pass

    async def synchroniser(self) -> int:
        """Un tour d'anti-entropie avec tous les pairs. Renvoie le nombre d'éléments reçus."""
        resultats = await asyncio.gather(*(self._echanger(p) for p in self.stubs))
        return sum(resultats)

    async def _echanger(self, pid: str) -> int:
        try:
            rep = await self.stubs[pid].Fusionner(vers_pb(self.id, self.registre.etat()), timeout=self.delai_rpc)
        except grpc.aio.AioRpcError as e:
            if self.joignables.get(pid):
                log.warning("[%s] pair %s injoignable (%s)", self.id, pid, e.code().name)
            self.joignables[pid] = False
            return 0
        if not self.joignables.get(pid):
            log.info("[%s] pair %s joignable", self.id, pid)
        self.joignables[pid] = True
        nouveaux = self.registre.fusionner(**depuis_pb(rep))
        if nouveaux:
            log.info("[%s] %d élément(s) reçu(s) de %s", self.id, nouveaux, pid)
        return nouveaux


class ServiceReplication(pb_grpc.ReplicationServicer):
    def __init__(self, ident: str, registre: Registre):
        self.id = ident
        self.registre = registre

    async def Fusionner(self, requete, contexte):
        nouveaux = self.registre.fusionner(**depuis_pb(requete))
        if nouveaux:
            log.info("[%s] %d élément(s) reçu(s) de %s", self.id, nouveaux, requete.replique)
        return vers_pb(self.id, self.registre.etat())
