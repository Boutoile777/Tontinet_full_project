"""Raft simplifié — module 3, leçon 3.3.2 (Ongaro et Ousterhout, 2014, §5).

Ce qui est implémenté :
  - élection du leader : mandats (termes), délai d'élection aléatoire, vote
    unique par mandat, vote seulement pour un candidat au journal au moins
    aussi à jour (§5.2, §5.4.1) ;
  - réplication du journal : AppendEntries avec vérification de cohérence
    (index et terme précédents), troncature des entrées divergentes (§5.3) ;
  - validation : une entrée est validée quand une majorité l'a écrite, et
    seulement si elle est du mandat courant (§5.4.2) ; un nouveau leader
    ajoute une entrée « noop » pour valider celles des mandats précédents ;
  - persistance du terme, du vote et du journal avant toute réponse ;
  - relais : une réplique suiveuse transmet les commandes au leader ;
  - pré-vote (§9.6 de la thèse d'Ongaro) : avant d'augmenter son terme, un
    candidat vérifie qu'une majorité voterait pour lui. Un serveur isolé du
    réseau ne fait donc plus monter son terme, et ne force plus le vrai leader
    à abdiquer quand il revient.

Ce qui ne l'est pas (inutile pour 3 serveurs fixes) : instantanés (snapshots)
et compaction du journal, changement de composition du groupe.

Garanties : avec 3 serveurs, le groupe tolère 1 panne par arrêt (n = 2f + 1).
Une minorité isolée ne peut rien valider : pas de cerveau divisé.
"""
from __future__ import annotations

import asyncio
import json
import logging
import random
import time

import grpc

from . import tls
from .domaine.machine import MachineEtats
from .domaine.modeles import ErreurMetier
from .pb import tontinet_pb2 as pb
from .pb import tontinet_pb2_grpc as pb_grpc

log = logging.getLogger("raft")

SUIVEUR, CANDIDAT, LEADER = "SUIVEUR", "CANDIDAT", "LEADER"
LOT_MAX = 100  # entrées max par AjouterEntrees

# Par défaut, gRPC espace ses tentatives de reconnexion jusqu'à 2 minutes. Une
# réplique qui revient de panne ne recevrait alors pas les battements du
# leader, déclencherait une élection inutile et perturberait le groupe.
OPTIONS_CANAL = [
    ("grpc.initial_reconnect_backoff_ms", 200),
    ("grpc.min_reconnect_backoff_ms", 200),
    ("grpc.max_reconnect_backoff_ms", 1000),
]


class NoeudRaft:
    def __init__(
        self,
        ident: str,
        pairs: dict[str, str],
        stockage,
        machine: MachineEtats,
        election_min: float = 1.0,
        election_max: float = 2.0,
        battement: float = 0.25,
        delai_rpc: float = 0.5,
        delai_commande: float = 5.0,
    ):
        self.id = ident
        self.adresses_pairs = pairs  # {"r2": "r2:50051", ...}
        self.stockage = stockage
        self.machine = machine
        self.election_min, self.election_max = election_min, election_max
        self.battement = battement
        self.delai_rpc = delai_rpc
        self.delai_commande = delai_commande

        # État durable (relu au redémarrage)
        self.terme, self.vote = stockage.charger_meta()
        self.journal: list[tuple[int, str]] = stockage.charger_journal()  # indice i -> journal[i-1]

        # État volatil
        self.role = SUIVEUR
        self.leader: str | None = None
        self.commit = 0
        self.applique = 0
        self.next_index: dict[str, int] = {}
        self.match_index: dict[str, int] = {}
        self._attente: dict[int, tuple[int, asyncio.Future]] = {}
        self._en_vol: set[str] = set()
        self._reveil = asyncio.Event()
        self._taches: list[asyncio.Task] = []
        self._canaux: dict[str, grpc.aio.Channel] = {}
        # Appelé après chaque commande appliquée (avec la commande) : permet à
        # la réplique de réagir, par exemple aller chercher des cotisations.
        self.apres_application = None
        self.stubs: dict[str, pb_grpc.RaftStub] = {}
        self._contact_leader: float | None = None  # dernier message reçu d'un leader
        self._reinitialiser_minuteur()

    # ================================================================ outils
    @property
    def majorite(self) -> int:
        return (len(self.adresses_pairs) + 1) // 2 + 1

    @property
    def dernier_index(self) -> int:
        return len(self.journal)

    def terme_a(self, indice: int) -> int:
        return self.journal[indice - 1][0] if indice > 0 else 0

    def _reinitialiser_minuteur(self):
        self._dernier_contact = time.monotonic()
        self._delai_election = random.uniform(self.election_min, self.election_max)

    def _leader_recent(self) -> bool:
        """Avons-nous des nouvelles d'un leader vivant depuis moins d'un délai d'élection minimal ?"""
        if self.role == LEADER:
            return True
        return (self._contact_leader is not None
                and time.monotonic() - self._contact_leader < self.election_min)

    def _persister_meta(self):
        self.stockage.sauver_meta(self.terme, self.vote)

    def infos(self) -> dict:
        return {
            "replique": self.id,
            "role": self.role,
            "terme": self.terme,
            "leader": self.leader,
            "dernier_index": self.dernier_index,
            "commit": self.commit,
            "applique": self.applique,
        }

    # ================================================================ cycle de vie
    async def demarrer(self):
        for pid, adresse in self.adresses_pairs.items():
            canal = tls.canal(adresse, OPTIONS_CANAL)  # TLS mutuel si configuré (RG7)
            self._canaux[pid] = canal
            self.stubs[pid] = pb_grpc.RaftStub(canal)
        self._taches.append(asyncio.create_task(self._boucle_election()))
        log.info("[%s] démarré au terme %d, journal de %d entrées", self.id, self.terme, self.dernier_index)

    async def arreter(self):
        for t in self._taches:
            t.cancel()
        await asyncio.gather(*self._taches, return_exceptions=True)
        self._taches.clear()
        self._echouer_attentes("réplique arrêtée")
        for canal in self._canaux.values():
            await canal.close()

    # ================================================================ élection
    async def _boucle_election(self):
        while True:
            await asyncio.sleep(0.05)
            if self.role != LEADER and time.monotonic() - self._dernier_contact >= self._delai_election:
                await self._election()

    async def _election(self):
        self._reinitialiser_minuteur()
        if self.majorite > 1 and not await self._pre_vote():
            return  # pas de majorité joignable, ou un leader est encore actif : on garde notre terme
        self.terme += 1
        self.role = CANDIDAT
        self.vote = self.id
        self.leader = None
        self._persister_meta()
        self._reinitialiser_minuteur()
        terme_election = self.terme
        log.info("[%s] délai écoulé : candidat au terme %d", self.id, terme_election)

        votes = 1
        if votes >= self.majorite:  # groupe d'un seul serveur
            self._devenir_leader()
            return
        demande = pb.DemandeVote(
            terme=terme_election,
            candidat=self.id,
            dernier_index=self.dernier_index,
            dernier_terme=self.terme_a(self.dernier_index),
        )
        appels = [asyncio.create_task(self._appel(stub.DemanderVote, demande)) for stub in self.stubs.values()]
        for prochain in asyncio.as_completed(appels):
            rep = await prochain
            if rep is None:
                continue
            if rep.terme > self.terme:
                self._devenir_suiveur(rep.terme)
                return
            if self.role != CANDIDAT or self.terme != terme_election:
                return  # entre-temps : un autre leader s'est manifesté
            if rep.accorde:
                votes += 1
                if votes >= self.majorite:
                    self._devenir_leader()
                    return

    async def _pre_vote(self) -> bool:
        """Tour de sondage sans effet de bord : une majorité voterait-elle pour nous ?"""
        demande = pb.DemandeVote(
            terme=self.terme + 1,
            candidat=self.id,
            dernier_index=self.dernier_index,
            dernier_terme=self.terme_a(self.dernier_index),
            pre_vote=True,
        )
        terme_depart = self.terme
        reponses = await asyncio.gather(*(self._appel(s.DemanderVote, demande) for s in self.stubs.values()))
        if self.terme != terme_depart or self.role == LEADER:
            return False  # un autre leader s'est manifesté pendant le sondage
        # (on peut être encore CANDIDAT après une élection perdue à égalité : c'est permis)
        oui = 1 + sum(1 for r in reponses if r is not None and r.accorde)
        if oui < self.majorite:
            log.info("[%s] pré-vote perdu (%d/%d) : on reste au terme %d",
                     self.id, oui, len(self.stubs) + 1, self.terme)
            return False
        return True

    async def _appel(self, methode, requete):
        """Appel gRPC avec délai d'attente ; None si le pair est injoignable."""
        try:
            return await methode(requete, timeout=self.delai_rpc)
        except (grpc.aio.AioRpcError, asyncio.TimeoutError):
            return None

    def _devenir_suiveur(self, terme: int, leader: str | None = None):
        ancien_role = self.role
        if terme > self.terme:
            self.terme = terme
            self.vote = None
            self._persister_meta()
        self.role = SUIVEUR
        self.leader = leader
        if ancien_role == LEADER:
            log.info("[%s] n'est plus leader (terme %d)", self.id, self.terme)
            self._echouer_attentes("leadership perdu : réessayer")

    def _devenir_leader(self):
        self.role = LEADER
        self.leader = self.id
        self.next_index = {p: self.dernier_index + 1 for p in self.adresses_pairs}
        self.match_index = {p: 0 for p in self.adresses_pairs}
        log.info("[%s] ÉLU LEADER au terme %d", self.id, self.terme)
        # Entrée vide du mandat courant : permet de valider les entrées des
        # mandats précédents encore en suspens (§5.4.2).
        self._ajouter_local({"op": "noop"})
        self._taches.append(asyncio.create_task(self._boucle_leader(self.terme)))

    # ================================================================ leader
    async def _boucle_leader(self, terme_leader: int):
        while self.role == LEADER and self.terme == terme_leader:
            self._diffuser()
            self._reveil.clear()
            try:
                await asyncio.wait_for(self._reveil.wait(), timeout=self.battement)
            except asyncio.TimeoutError:
                pass

    def _diffuser(self):
        """Envoie à chaque pair les entrées qui lui manquent (ou un battement)."""
        for pid in self.adresses_pairs:
            if pid not in self._en_vol:
                self._en_vol.add(pid)
                asyncio.create_task(self._repliquer_vers(pid))

    async def _repliquer_vers(self, pid: str):
        try:
            terme = self.terme
            ni = self.next_index[pid]
            prec = ni - 1
            lot = self.journal[prec : prec + LOT_MAX]
            req = pb.AjoutEntrees(
                terme=terme,
                leader=self.id,
                index_prec=prec,
                terme_prec=self.terme_a(prec),
                entrees=[pb.Entree(terme=t, commande=c) for t, c in lot],
                commit_leader=self.commit,
            )
            rep = await self._appel(self.stubs[pid].AjouterEntrees, req)
            if rep is None:
                return
            if rep.terme > self.terme:
                self._devenir_suiveur(rep.terme)
                return
            if self.role != LEADER or self.terme != terme:
                return
            if rep.succes:
                fin = prec + len(lot)
                self.match_index[pid] = max(self.match_index[pid], fin)
                self.next_index[pid] = self.match_index[pid] + 1
                self._avancer_commit()
                if self.next_index[pid] <= self.dernier_index:
                    self._reveil.set()  # il reste des entrées à envoyer
            else:
                # Journal du suiveur incohérent : on recule et on réessaie.
                self.next_index[pid] = max(1, rep.index_conflit or prec)
                self._reveil.set()
        finally:
            self._en_vol.discard(pid)

    def _avancer_commit(self):
        for n in range(self.dernier_index, self.commit, -1):
            if self.terme_a(n) != self.terme:
                break  # on ne valide par comptage que les entrées du mandat courant
            copies = 1 + sum(1 for m in self.match_index.values() if m >= n)
            if copies >= self.majorite:
                self.commit = n
                self._appliquer_valides()
                self._reveil.set()  # annoncer tout de suite le nouveau commit aux suiveurs
                break

    def _ajouter_local(self, commande: dict) -> int:
        texte = json.dumps(commande, sort_keys=True, ensure_ascii=False)
        indice = self.dernier_index + 1
        self.journal.append((self.terme, texte))
        self.stockage.tronquer_et_ajouter(indice, [(self.terme, texte)])
        self._reveil.set()
        if self.majorite == 1:
            self._avancer_commit()
        return indice

    # ================================================================ application
    def _appliquer_valides(self):
        while self.applique < self.commit:
            self.applique += 1
            terme, texte = self.journal[self.applique - 1]
            try:
                resultat = self.machine.appliquer(json.loads(texte))
            except ErreurMetier as e:
                resultat = e
            if self.apres_application and not isinstance(resultat, ErreurMetier):
                self.apres_application(json.loads(texte))
            attente = self._attente.pop(self.applique, None)
            if attente is not None:
                terme_attendu, fut = attente
                if fut.done():
                    continue
                if terme_attendu != terme:
                    fut.set_exception(ErreurMetier(503, "commande écrasée par un nouveau leader : réessayer"))
                elif isinstance(resultat, ErreurMetier):
                    fut.set_exception(resultat)
                else:
                    fut.set_result(resultat)

    def _echouer_attentes(self, raison: str):
        for _, fut in self._attente.values():
            if not fut.done():
                fut.set_exception(ErreurMetier(503, raison))
        self._attente.clear()

    # ================================================================ API interne
    async def attendre(self, condition, delai: float | None = None) -> bool:
        """Sur un suiveur, attend (brièvement) que `condition()` devienne vraie.

        Un suiveur apprend qu'une entrée est validée au battement suivant du
        leader. Une requête qui suit de près une écriture critique (créer puis
        inscrire, lancer puis cotiser) peut donc arriver trop tôt : on laisse
        le temps à la réplique de se mettre à jour plutôt que de répondre 404.
        """
        if condition():
            return True
        fin = time.monotonic() + (delai if delai is not None else 4 * self.battement + 0.5)
        while time.monotonic() < fin:
            await asyncio.sleep(0.02)
            if condition():
                return True
        return False

    async def soumettre(self, commande: dict, relais: bool = True) -> dict:
        """Fait valider une commande critique par le groupe et renvoie son résultat.

        Sur un suiveur, la commande est transmise au leader (une seule fois).
        Lève ErreurMetier(503) s'il n'y a pas de majorité joignable : côté
        minoritaire d'une partition, le système choisit la cohérence (CP).
        """
        if self.role == LEADER:
            fut = asyncio.get_running_loop().create_future()
            # On s'inscrit en attente AVANT d'ajouter : dans un groupe d'un seul
            # serveur, l'entrée est validée immédiatement par _ajouter_local.
            self._attente[self.dernier_index + 1] = (self.terme, fut)
            self._ajouter_local(commande)
            try:
                return await asyncio.wait_for(asyncio.shield(fut), timeout=self.delai_commande)
            except asyncio.TimeoutError:
                raise ErreurMetier(503, "pas de majorité joignable : commande non validée, réessayer")
        if relais and (self.leader is None or self.leader not in self.stubs):
            # Juste après une élection, un suiveur n'apprend le nom du nouveau
            # leader qu'à son premier battement : patienter un peu avant le 503.
            await self.attendre(lambda: self.role == LEADER or self.leader in self.stubs)
            if self.role == LEADER:
                return await self.soumettre(commande, relais)
        if not relais or self.leader is None or self.leader not in self.stubs:
            raise ErreurMetier(503, "aucun leader connu pour l'instant : réessayer")
        try:
            rep = await self.stubs[self.leader].Soumettre(
                pb.Commande(json=json.dumps(commande, ensure_ascii=False)), timeout=self.delai_commande + 1
            )
        except grpc.aio.AioRpcError as e:
            raise ErreurMetier(503, f"leader {self.leader} injoignable ({e.code().name}) : réessayer")
        if rep.ok:
            return json.loads(rep.json)
        raise ErreurMetier(rep.code or 503, rep.erreur)

    # ================================================================ gestionnaires RPC
    async def recevoir_vote(self, req: pb.DemandeVote) -> pb.Vote:
        mon_dernier_terme = self.terme_a(self.dernier_index)
        a_jour = req.dernier_terme > mon_dernier_terme or (
            req.dernier_terme == mon_dernier_terme and req.dernier_index >= self.dernier_index
        )
        if req.pre_vote:
            # Ni terme ni vote modifiés. On dit « oui » seulement si le terme
            # proposé est plus grand, le journal du candidat à jour, et si nous
            # n'avons plus de nouvelles du leader.
            accorde = req.terme > self.terme and a_jour and not self._leader_recent()
            return pb.Vote(terme=self.terme, accorde=accorde)
        if req.terme > self.terme:
            self._devenir_suiveur(req.terme)
        accorde = False
        if req.terme == self.terme and self.vote in (None, req.candidat):
            if a_jour:
                self.vote = req.candidat
                self._persister_meta()  # avant de répondre !
                self._reinitialiser_minuteur()
                accorde = True
        return pb.Vote(terme=self.terme, accorde=accorde)

    async def recevoir_ajout(self, req: pb.AjoutEntrees) -> pb.ReponseAjout:
        if req.terme < self.terme:
            return pb.ReponseAjout(terme=self.terme, succes=False)
        if req.terme > self.terme or self.role != SUIVEUR:
            self._devenir_suiveur(req.terme, req.leader)
        if self.leader != req.leader:
            log.info("[%s] suit le leader %s (terme %d)", self.id, req.leader, req.terme)
        self.leader = req.leader
        self._contact_leader = time.monotonic()
        self._reinitialiser_minuteur()

        # Vérification de cohérence : avons-nous l'entrée précédente, au bon terme ?
        if req.index_prec > self.dernier_index:
            return pb.ReponseAjout(terme=self.terme, succes=False, index_conflit=self.dernier_index + 1)
        if req.index_prec > 0 and self.terme_a(req.index_prec) != req.terme_prec:
            terme_conflit = self.terme_a(req.index_prec)
            i = req.index_prec
            while i > 1 and self.terme_a(i - 1) == terme_conflit:
                i -= 1
            return pb.ReponseAjout(terme=self.terme, succes=False, index_conflit=i)

        # Ajout : on saute les entrées déjà présentes, on tronque à la première divergence.
        debut = req.index_prec + 1
        entrees = list(req.entrees)
        k = 0
        while k < len(entrees) and debut + k <= self.dernier_index and self.terme_a(debut + k) == entrees[k].terme:
            k += 1
        if k < len(entrees):
            reste = [(e.terme, e.commande) for e in entrees[k:]]
            self.journal = self.journal[: debut + k - 1] + reste
            self.stockage.tronquer_et_ajouter(debut + k, reste)

        if req.commit_leader > self.commit:
            self.commit = min(req.commit_leader, req.index_prec + len(entrees))
            self._appliquer_valides()
        return pb.ReponseAjout(terme=self.terme, succes=True)


class ServiceRaft(pb_grpc.RaftServicer):
    """Adaptateur gRPC entrant : traduit les RPC vers le nœud."""

    def __init__(self, noeud: NoeudRaft):
        self.noeud = noeud

    async def DemanderVote(self, requete, contexte):
        return await self.noeud.recevoir_vote(requete)

    async def AjouterEntrees(self, requete, contexte):
        return await self.noeud.recevoir_ajout(requete)

    async def Soumettre(self, requete, contexte):
        try:
            # relais=False : un nœud qui n'est plus leader ne relaie pas à son tour (pas de boucle)
            res = await self.noeud.soumettre(json.loads(requete.json), relais=False)
            return pb.Resultat(ok=True, json=json.dumps(res, ensure_ascii=False))
        except ErreurMetier as e:
            return pb.Resultat(ok=False, code=e.code, erreur=e.message)
