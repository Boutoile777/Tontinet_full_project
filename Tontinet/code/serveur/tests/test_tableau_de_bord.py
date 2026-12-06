"""Tableau de bord web de l'organisatrice : connexion par mot de passe (jeton de
8 h, valable sur toutes les répliques), accès MQTT donné après la connexion."""
from __future__ import annotations

from test_grappe import MDP_ORGANISATRICE, Grappe, lancer

from tontinet.auth import Authentification


def test_connexion_organisatrice(tmp_path):
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        await g.attendre_leader()
        sans = {"headers": {}}

        # Mauvais mot de passe : 401 ; pas de flux MQTT sans connexion
        r = await g.requete("r1", "POST", "/organisatrice/connexion", **sans, json={"mot_de_passe": "faux"})
        assert r.status_code == 401
        assert (await g.requete("r1", "GET", "/organisatrice/mqtt", **sans)).status_code == 401

        # Bon mot de passe : un jeton accepté par TOUTES les répliques (pas de compte Raft à attendre)
        r = await g.requete("r1", "POST", "/organisatrice/connexion", **sans,
                            json={"mot_de_passe": MDP_ORGANISATRICE})
        assert r.status_code == 200, r.text
        assert r.json()["expire_dans"] == 8 * 3600
        h = {"headers": {"Authorization": f"Bearer {r.json()['acces']}"}}
        for rid in g.ports:
            r = await g.requete(rid, "PUT", "/tontines/zogbo", **h,
                                json={"nom": "Femmes de Zogbo", "montant": 2000, "nb_membres": 2})
            assert r.status_code == 200, (rid, r.text)
            assert (await g.requete(rid, "GET", "/collecteurs", **h)).status_code == 200

        # Flux temps réel : compte organisatrice (lecture seule), donné après la connexion
        r = await g.requete("r2", "GET", "/organisatrice/mqtt", **h)
        assert r.status_code == 200, r.text
        assert r.json() == {"utilisateur": "organisatrice", "mot_de_passe": "mqtt-orga", "chemin": "/mqtt",
                            "sujets": ["tontinet/+/evenements", "tontinet/+/signalements"]}

        # Un collecteur n'y a pas accès
        await g.requete("r1", "PUT", "/collecteurs/koffi@gmail.com",
                        json={"nom": "Koffi", "tontines": ["zogbo"], "mot_de_passe": "provisoire-1"})
        r = await g.requete("r1", "POST", "/connexion", **sans,
                            json={"email": "koffi@gmail.com", "mot_de_passe": "provisoire-1"})
        hc = {"headers": {"Authorization": f"Bearer {r.json()['acces']}"}}
        assert (await g.requete("r1", "GET", "/organisatrice/mqtt", **hc)).status_code == 403

        # 5 échecs en 5 minutes : 429
        for _ in range(5):
            await g.requete("r3", "POST", "/organisatrice/connexion", **sans, json={"mot_de_passe": "x"})
        r = await g.requete("r3", "POST", "/organisatrice/connexion", **sans,
                            json={"mot_de_passe": MDP_ORGANISATRICE})
        assert r.status_code == 429
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def test_nouveau_mot_de_passe_revoque_les_jetons():
    """Changer MOT_DE_PASSE_ORGANISATRICE invalide les jetons déjà remis."""
    avant = Authentification("secret", "cle", machine=None, mot_de_passe_organisatrice="ancien")
    jeton = avant.connexion_organisatrice("ancien")["acces"]
    assert avant.session({"authorization": f"Bearer {jeton}"}).organisatrice
    apres = Authentification("secret", "cle", machine=None, mot_de_passe_organisatrice="nouveau")
    try:
        apres.session({"authorization": f"Bearer {jeton}"})
    except Exception as e:  # ErreurMetier 401
        assert e.code == 401
    else:
        raise AssertionError("jeton accepté après changement du mot de passe")
    # Sans mot de passe configuré : connexion impossible
    vide = Authentification("secret", "cle", machine=None)
    try:
        vide.connexion_organisatrice("")
    except Exception as e:
        assert e.code == 401
    else:
        raise AssertionError("connexion sans mot de passe configuré")
