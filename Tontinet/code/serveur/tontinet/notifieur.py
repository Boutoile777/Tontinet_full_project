"""Publication des notifications sur le courtier MQTT (RG6) — module 2, leçon 2.4.1.

Sujets :
  tontinet/{tontine}/membres/{membre}          QoS 1, non retenu : accusé de cotisation
  tontinet/{tontine}/tours/{n}/beneficiaire    QoS 1, RETENU : c'est un état, un membre
                                               qui s'abonne plus tard doit le connaître
  tontinet/{tontine}/membres/{m}/mon-tour      QoS 1, RETENU : « c'est votre tour » (début du tour
                                               dont le membre est bénéficiaire)
  tontinet/{tontine}/evenements                QoS 1 : flux complet (suivi de l'organisatrice)

Types de messages pour le membre : cotisation_enregistree, fiche_modifiee (noms
des champs seulement, jamais le numéro ni le NPI : RG7), votre_tour,
beneficiaire_designe (cagnotte versée).

Chaque message porte un `id_evenement` stable : le client déduplique (QoS 1 =
au moins une fois, donc doublons possibles).

Accès (RG7) : plus d'anonyme. Les répliques se connectent avec le compte
`serveur`, qui administre aussi les comptes des membres par le module de
sécurité dynamique de Mosquitto (`$CONTROL/dynamic-security/v1`) : chaque
membre ne peut s'abonner qu'à ses propres sujets.
Si le courtier est injoignable, paho garde les messages QoS 1 en file et les
envoie à la reconnexion : la notification ne bloque jamais l'enregistrement.
"""
from __future__ import annotations

import json
import logging
import os

log = logging.getLogger("notifieur")


class Notifieur:
    def __init__(self, hote: str, port: int, client_id: str, contexte_tls=None,
                 utilisateur: str = "", mot_de_passe: str = ""):
        import paho.mqtt.client as mqtt

        self.client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id=client_id)
        if utilisateur:
            self.client.username_pw_set(utilisateur, mot_de_passe)
            # À chaque connexion, avant toute publication : rôles et compte de
            # l'organisatrice (commandes rejouables, « existe déjà » ignoré).
            self.client.on_connect = lambda *_: self._preparer_courtier()
        self.mot_de_passe_organisatrice = os.environ.get("MQTT_MOT_DE_PASSE_ORGANISATRICE", "")
        if contexte_tls is not None:
            self.client.tls_set_context(contexte_tls)  # MQTT sur TLS, port 8883 (RG7)
        self.client.max_queued_messages_set(10_000)
        self.client.reconnect_delay_set(min_delay=1, max_delay=30)
        self.client.connect_async(hote, port, keepalive=30)
        self.client.loop_start()
        self.publies: list[tuple[str, dict]] = []

    def publier(self, sujet: str, message: dict, retenu: bool = False):
        texte = json.dumps(message, ensure_ascii=False)
        self.client.publish(sujet, texte, qos=1, retain=retenu)
        log.info("MQTT %s %s", sujet, texte)

    def _controle(self, commandes: list[dict]):
        self.client.publish("$CONTROL/dynamic-security/v1", json.dumps({"commands": commandes}), qos=1)

    def _preparer_courtier(self):
        acl = lambda role, type_, sujet: {"command": "addRoleACL", "rolename": role,  # noqa: E731
                                          "acltype": type_, "topic": sujet, "allow": True}
        commandes = [
            {"command": "createRole", "rolename": "publication"},
            acl("publication", "publishClientSend", "tontinet/#"),
            {"command": "addClientRole", "username": "serveur", "rolename": "publication"},
            {"command": "createRole", "rolename": "suivi"},
            acl("suivi", "subscribePattern", "tontinet/+/evenements"),
            acl("suivi", "subscribePattern", "tontinet/+/signalements"),
        ]
        if self.mot_de_passe_organisatrice:
            commandes += [
                {"command": "createClient", "username": "organisatrice",
                 "password": self.mot_de_passe_organisatrice, "roles": [{"rolename": "suivi"}]},
                {"command": "setClientPassword", "username": "organisatrice",
                 "password": self.mot_de_passe_organisatrice},
            ]
        self._controle(commandes)
        log.info("MQTT : rôles du courtier vérifiés")

    def autoriser_membre(self, utilisateur: str, mot_de_passe: str, sujets: list[str]):
        """Crée (ou met à jour) le compte MQTT d'un membre : il ne pourra
        s'abonner qu'à `sujets`. Toutes les commandes sont rejouables : « existe
        déjà » est simplement ignoré par le courtier."""
        commandes = [{"command": "createRole", "rolename": utilisateur}]
        commandes += [{"command": "addRoleACL", "rolename": utilisateur, "acltype": "subscribePattern",
                       "topic": s, "allow": True} for s in sujets]
        commandes += [
            {"command": "createClient", "username": utilisateur, "password": mot_de_passe,
             "roles": [{"rolename": utilisateur}]},
            {"command": "setClientPassword", "username": utilisateur, "password": mot_de_passe},
            {"command": "addClientRole", "username": utilisateur, "rolename": utilisateur},
        ]
        self._controle(commandes)
        log.info("MQTT compte %s : %s", utilisateur, sujets)

    def arreter(self):
        self.client.loop_stop()
        self.client.disconnect()

    # ------------------------------------------------------------ messages métier
    def cotisation_enregistree(self, c, solde: int):
        msg = {
            "type": "cotisation_enregistree",
            "id_evenement": f"cotisation-{c.id}",
            "cotisation": c.id, "tontine": c.tontine, "tour": c.tour,
            "membre": c.membre, "montant": c.montant, "collecteur": c.collecteur,
            "solde_tour": solde,
        }
        self.publier(f"tontinet/{c.tontine}/membres/{c.membre}", msg)
        self.publier(f"tontinet/{c.tontine}/evenements", msg)

    def fiche_modifiee(self, tontine: str, membre: str, champs: list[str], par: str, version: str):
        msg = {"type": "fiche_modifiee", "id_evenement": f"fiche-{tontine}-{membre}-{version}",
               "tontine": tontine, "membre": membre, "champs": champs, "par": par}
        self.publier(f"tontinet/{tontine}/membres/{membre}", msg)
        self.publier(f"tontinet/{tontine}/evenements", msg)

    def votre_tour(self, tontine: str, tour: int, beneficiaire: str, montant: int):
        """Début du tour dont le membre est bénéficiaire. Retenu : un membre qui
        s'abonne plus tard (activation, téléphone rallumé) le reçoit quand même."""
        msg = {"type": "votre_tour", "id_evenement": f"tour-{tontine}-{tour}",
               "tontine": tontine, "tour": tour, "beneficiaire": beneficiaire, "montant": montant}
        self.publier(f"tontinet/{tontine}/membres/{beneficiaire}/mon-tour", msg, retenu=True)
        self.publier(f"tontinet/{tontine}/evenements", msg)

    def beneficiaire_designe(self, tontine: str, tour: int, beneficiaire: str, montant: int):
        msg = {
            "type": "beneficiaire_designe",
            "id_evenement": f"versement-{tontine}-{tour}",
            "tontine": tontine, "tour": tour, "beneficiaire": beneficiaire, "montant": montant,
        }
        self.publier(f"tontinet/{tontine}/tours/{tour}/beneficiaire", msg, retenu=True)
        self.publier(f"tontinet/{tontine}/evenements", msg)


class NotifieurMemoire(Notifieur):
    """Notifieur sans courtier, pour les tests : garde les messages en mémoire."""

    def __init__(self):
        self.publies = []
        self.autorisations: dict[str, tuple[str, list[str]]] = {}

    def autoriser_membre(self, utilisateur, mot_de_passe, sujets):
        self.autorisations[utilisateur] = (mot_de_passe, list(sujets))

    def publier(self, sujet, message, retenu=False):
        self.publies.append((sujet, message))

    def arreter(self):
        pass
