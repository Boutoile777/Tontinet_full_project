"""Chiffrement des échanges (RG7 : données personnelles protégées en transit).

Trois variables d'environnement, toutes ou aucune :
  TLS_CA     certificat de l'autorité de certification du projet
  TLS_CERT   certificat de ce serveur (sert aussi de certificat client)
  TLS_CLE    clé privée correspondante

Si elles sont absentes (tests unitaires), les échanges restent en clair.
Dans le docker-compose, elles sont toujours fournies :
  - REST (uvicorn) en HTTPS ;
  - gRPC entre répliques en TLS **mutuel** : chaque réplique présente son
    certificat, et une réplique refuse un pair qui n'est pas signé par l'AC ;
  - MQTT vers Mosquitto sur 8883 (TLS) ;
  - appels au prestataire en HTTPS, certificat vérifié.
"""
from __future__ import annotations

import os
import ssl
from dataclasses import dataclass
from pathlib import Path

import grpc


@dataclass(frozen=True)
class ConfigTLS:
    ca: str
    cert: str
    cle: str

    @classmethod
    def depuis_env(cls) -> "ConfigTLS | None":
        valeurs = [os.environ.get(v, "") for v in ("TLS_CA", "TLS_CERT", "TLS_CLE")]
        if not any(valeurs):
            return None
        if not all(valeurs):
            raise RuntimeError("TLS_CA, TLS_CERT et TLS_CLE doivent être fournis ensemble")
        return cls(*valeurs)

    def _lire(self) -> tuple[bytes, bytes, bytes]:
        return Path(self.ca).read_bytes(), Path(self.cert).read_bytes(), Path(self.cle).read_bytes()

    # -------------------------------------------------------------- gRPC
    def identifiants_serveur(self) -> grpc.ServerCredentials:
        ca, cert, cle = self._lire()
        return grpc.ssl_server_credentials([(cle, cert)], root_certificates=ca,
                                           require_client_auth=True)

    def identifiants_client(self) -> grpc.ChannelCredentials:
        ca, cert, cle = self._lire()
        return grpc.ssl_channel_credentials(root_certificates=ca, private_key=cle, certificate_chain=cert)

    # -------------------------------------------------------------- HTTP(S), MQTT
    def contexte_client(self) -> ssl.SSLContext:
        """Vérifie le certificat du serveur appelé (prestataire, courtier MQTT)."""
        return ssl.create_default_context(cafile=self.ca)


def canal(adresse: str, options) -> grpc.aio.Channel:
    """Canal gRPC vers un pair : chiffré et authentifié si TLS est configuré."""
    tls = ConfigTLS.depuis_env()
    if tls is None:
        return grpc.aio.insecure_channel(adresse, options=options)
    return grpc.aio.secure_channel(adresse, tls.identifiants_client(), options=options)


def ouvrir_port(serveur: grpc.aio.Server, adresse: str):
    tls = ConfigTLS.depuis_env()
    if tls is None:
        serveur.add_insecure_port(adresse)
    else:
        serveur.add_secure_port(adresse, tls.identifiants_serveur())
