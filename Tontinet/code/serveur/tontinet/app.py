"""Assemblage d'une réplique TontiNet et point d'entrée.

Une réplique = un processus qui fait tourner, dans la même boucle asyncio :
  - le serveur gRPC interne (Raft + anti-entropie), port 50051 ;
  - l'API REST publique (FastAPI/uvicorn), port 8000, en HTTPS si TLS est configuré ;
  - les tâches de fond : élection Raft, anti-entropie, saga du versement.

Configuration par variables d'environnement (voir docker-compose.yml).
"""
from __future__ import annotations

import asyncio
import logging
import os
from dataclasses import dataclass, field

import grpc

from . import tls
from .api import creer_api
from .auth import Authentification
from .domaine.machine import MachineEtats
from .domaine.registre import Registre
from .notifieur import Notifieur, NotifieurMemoire
from .paiement import ClientPaiement
from .pb import tontinet_pb2_grpc as pb_grpc
from .raft import NoeudRaft, ServiceRaft
from .replication import Replicateur, ServiceReplication
from .saga import ServiceVersement
from .stockage import Stockage


def _pairs(texte: str) -> dict[str, str]:
    """"r2=r2:50051,r3=r3:50051" -> {"r2": "r2:50051", "r3": "r3:50051"}"""
    return dict(p.split("=", 1) for p in texte.split(",") if p.strip())


@dataclass
class Config:
    id: str = "r1"
    pairs: dict[str, str] = field(default_factory=dict)
    port_http: int = 8000
    port_grpc: int = 50051
    donnees: str = "donnees/r1.db"
    mqtt_hote: str = ""
    mqtt_port: int = 1883
    mqtt_utilisateur: str = ""
    mqtt_mot_de_passe: str = ""
    prestataire_url: str = "http://localhost:9000"
    election_min: float = 1.0
    election_max: float = 2.0
    battement: float = 0.25
    anti_entropie: float = 1.0
    periode_saga: float = 1.0
    # TP7 : secret commun des répliques pour signer les jetons, clé de l'organisatrice
    secret_jetons: str = ""
    cle_organisatrice: str = ""
    # Tableau de bord web de l'organisatrice : mot de passe, et son compte MQTT (WebSocket)
    mot_de_passe_organisatrice: str = ""
    mqtt_mot_de_passe_organisatrice: str = ""

    @classmethod
    def depuis_env(cls) -> "Config":
        e = os.environ
        rid = e.get("REPLIQUE", "r1")
        return cls(
            id=rid,
            pairs=_pairs(e.get("PAIRS", "")),
            port_http=int(e.get("PORT_HTTP", 8000)),
            port_grpc=int(e.get("PORT_GRPC", 50051)),
            donnees=e.get("DONNEES", f"donnees/{rid}.db"),
            mqtt_hote=e.get("MQTT_HOTE", ""),
            mqtt_port=int(e.get("MQTT_PORT", 1883)),
            mqtt_utilisateur=e.get("MQTT_UTILISATEUR", ""),
            mqtt_mot_de_passe=e.get("MQTT_MOT_DE_PASSE", ""),
            prestataire_url=e.get("PRESTATAIRE_URL", "http://localhost:9000"),
            secret_jetons=e.get("SECRET_JETONS", ""),
            cle_organisatrice=e.get("CLE_ORGANISATRICE", ""),
            mot_de_passe_organisatrice=e.get("MOT_DE_PASSE_ORGANISATRICE", ""),
            mqtt_mot_de_passe_organisatrice=e.get("MQTT_MOT_DE_PASSE_ORGANISATRICE", ""),
            election_min=float(e.get("ELECTION_MIN", 1.0)),
            election_max=float(e.get("ELECTION_MAX", 2.0)),
            battement=float(e.get("BATTEMENT", 0.25)),
            anti_entropie=float(e.get("ANTI_ENTROPIE", 1.0)),
        )


class Replique:
    def __init__(self, config: Config, notifieur=None, transport_paiement=None):
        self.config = config
        self.id = config.id
        self.stockage = Stockage(config.donnees)
        self.machine = MachineEtats()
        self.auth = Authentification(config.secret_jetons, config.cle_organisatrice, self.machine,
                                     config.mot_de_passe_organisatrice)
        self.registre = Registre(self.machine, self.stockage)
        self.noeud = NoeudRaft(
            config.id, config.pairs, self.stockage, self.machine,
            election_min=config.election_min, election_max=config.election_max, battement=config.battement,
        )
        self.replicateur = Replicateur(config.id, config.pairs, self.registre, periode=config.anti_entropie)
        # Raft (CP) et l'anti-entropie (AP) avancent chacun à leur rythme : une
        # réplique peut apprendre qu'un tour est en versement avant d'avoir reçu
        # sa dernière cotisation. Dans ce cas, on va chercher les cotisations tout de suite.
        self.noeud.apres_application = (
            lambda cmd: self.replicateur.signaler() if cmd.get("op") == "debut_versement" else None)
        conf_tls = tls.ConfigTLS.depuis_env()
        contexte_tls = conf_tls.contexte_client() if conf_tls else None
        if notifieur is None:
            notifieur = (Notifieur(config.mqtt_hote, config.mqtt_port, f"serveur-{config.id}", contexte_tls,
                                   config.mqtt_utilisateur, config.mqtt_mot_de_passe)
                         if config.mqtt_hote else NotifieurMemoire())
        self.notifieur = notifieur
        self.paiement = ClientPaiement(config.prestataire_url, transport=transport_paiement,
                                       verify=contexte_tls or True)
        self.saga = ServiceVersement(self.noeud, self.registre, self.paiement, self.notifieur,
                                     periode=config.periode_saga)
        self.api = creer_api(self)
        self._grpc: grpc.aio.Server | None = None

    async def demarrer(self):
        self._grpc = grpc.aio.server()
        pb_grpc.add_RaftServicer_to_server(ServiceRaft(self.noeud), self._grpc)
        pb_grpc.add_ReplicationServicer_to_server(ServiceReplication(self.id, self.registre), self._grpc)
        tls.ouvrir_port(self._grpc, f"0.0.0.0:{self.config.port_grpc}")
        await self._grpc.start()
        await self.noeud.demarrer()
        await self.replicateur.demarrer()
        await self.saga.demarrer()

    async def arreter(self):
        await self.saga.arreter()
        await self.replicateur.arreter()
        await self.noeud.arreter()
        if self._grpc:
            await self._grpc.stop(grace=0)
        await self.paiement.fermer()
        self.notifieur.arreter()


async def principal():
    import uvicorn

    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)-12s %(message)s", datefmt="%H:%M:%S")
    config = Config.depuis_env()
    rep = Replique(config)
    await rep.demarrer()
    conf_tls = tls.ConfigTLS.depuis_env()
    https = {"ssl_certfile": conf_tls.cert, "ssl_keyfile": conf_tls.cle} if conf_tls else {}
    serveur = uvicorn.Server(uvicorn.Config(rep.api, host="0.0.0.0", port=config.port_http,
                                            log_level="warning", **https))
    try:
        await serveur.serve()
    finally:
        await rep.arreter()


if __name__ == "__main__":
    asyncio.run(principal())
