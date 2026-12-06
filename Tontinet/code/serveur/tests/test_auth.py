"""TP7 : connexion du collecteur, jetons, droits sur la tontine, plafond."""
from __future__ import annotations

from tontinet.auth import hacher, verifier
from test_grappe import Grappe, lancer, preparer_tontine


def test_empreinte_scrypt():
    e = hacher("secret123")
    assert e.startswith("scrypt$") and "secret123" not in e
    assert verifier("secret123", e) and not verifier("autre", e)
    assert hacher("secret123") != e  # sel aléatoire


def test_connexion_droits_revocation(tmp_path):
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        await g.attendre_leader()
        await preparer_tontine(g, "r1")
        await g.requete("r1", "PUT", "/tontines/autre", json={"nom": "Autre", "montant": 500, "nb_membres": 2})

        # l'organisatrice crée le compte (mot de passe provisoire)
        r = await g.requete("r2", "PUT", "/collecteurs/Koffi@Example.com",
                            json={"nom": "Koffi Agbo", "tontines": ["zogbo"], "mot_de_passe": "provisoire1"})
        assert r.status_code == 200, r.text
        assert r.json()["provisoire"] is True

        # sans jeton : refusé ; mauvais mot de passe : refusé
        assert (await g.requete("r3", "GET", "/tontines", headers={})).status_code == 401
        r = await g.requete("r3", "POST", "/connexion", headers={},
                            json={"email": "koffi@example.com", "mot_de_passe": "faux"})
        assert r.status_code == 401

        # connexion sur une autre réplique : le compte est passé par Raft
        await g.attendre(lambda: "koffi@example.com" in g.repliques["r3"].machine.comptes, message="compte répliqué")
        r = await g.requete("r3", "POST", "/connexion", headers={},
                            json={"email": "KOFFI@example.com", "mot_de_passe": "provisoire1"})
        assert r.status_code == 200, r.text
        j = r.json()
        assert j["doit_changer"] is True
        h = {"Authorization": f"Bearer {j['acces']}"}
        # provisoire : rien d'autre que changer le mot de passe
        assert (await g.requete("r3", "GET", "/tontines", headers=h)).status_code == 403
        r = await g.requete("r3", "POST", "/compte/mot-de-passe", headers=h,
                            json={"ancien": "provisoire1", "nouveau": "MonCode2026"})
        assert r.status_code == 200, r.text
        assert (await g.requete("r3", "GET", "/tontines", headers=h)).status_code == 401  # ancien jeton révoqué
        j = r.json()
        h = {"Authorization": f"Bearer {j['acces']}"}

        # le collecteur ne voit que ses tontines, ne saisit que pour elles
        r = await g.requete("r1", "GET", "/tontines", headers=h)
        assert [t["id"] for t in r.json()] == ["zogbo"]
        assert (await g.requete("r1", "GET", "/tontines/autre", headers=h)).status_code == 403
        c = {"tontine": "zogbo", "tour": 1, "membre": "m1", "montant": 2000, "collecteur": "koffi@example.com"}
        assert (await g.requete("r1", "PUT", "/cotisations/c1", headers=h, json=c)).status_code == 200
        r = await g.requete("r1", "PUT", "/cotisations/c2", headers=h, json={**c, "collecteur": "yao"})
        assert r.status_code == 403  # pas au nom d'un autre
        assert (await g.requete("r1", "PUT", "/tontines/x", headers=h,
                                json={"nom": "X", "montant": 1, "nb_membres": 2})).status_code == 403

        # rafraîchissement, puis déconnexion : tous les jetons tombent
        r = await g.requete("r2", "POST", "/connexion/rafraichir", headers={},
                            json={"rafraichissement": j["rafraichissement"]})
        assert r.status_code == 200
        h2 = {"Authorization": f"Bearer {r.json()['acces']}"}
        assert (await g.requete("r2", "POST", "/deconnexion", headers=h2)).status_code == 200
        await g.attendre(lambda: all(rep.machine.comptes["koffi@example.com"]["generation"] == 2
                                     for rep in g.repliques.values()), message="révocation répliquée")
        assert (await g.requete("r1", "GET", "/tontines", headers=h2)).status_code == 401
        r = await g.requete("r1", "POST", "/connexion/rafraichir", headers={},
                            json={"rafraichissement": j["rafraichissement"]})
        assert r.status_code == 401

        # mot de passe oublié : réponse neutre, demande visible par l'organisatrice
        r = await g.requete("r1", "POST", "/connexion/oubli", headers={}, json={"email": "inconnu@example.com"})
        assert r.status_code == 200
        r = await g.requete("r1", "POST", "/connexion/oubli", headers={}, json={"email": "koffi@example.com"})
        assert r.status_code == 200
        # la demande passe par Raft : r2 la voit au plus tard au battement suivant
        await g.attendre(lambda: g.repliques["r2"].machine.comptes["koffi@example.com"]["demande_reinit"],
                         message="demande répliquée")
        comptes = (await g.requete("r2", "GET", "/collecteurs")).json()
        assert comptes[0]["demande_reinit"]
        r = await g.requete("r2", "PUT", "/collecteurs/koffi@example.com/mot-de-passe", json={"mot_de_passe": "nouveau-123"})
        assert r.json()["provisoire"] is True and r.json()["demande_reinit"] is None

        # l'identifiant d'un collecteur est une adresse e-mail
        r = await g.requete("r1", "PUT", "/collecteurs/sans-arobase", json={"nom": "X", "mot_de_passe": "provisoire1"})
        assert r.status_code == 422

        # plafond du montant
        r = await g.requete("r1", "PUT", "/tontines/chere",
                            json={"nom": "Chère", "montant": 5_000_000, "nb_membres": 2})
        assert r.status_code == 422
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def test_trop_d_essais(tmp_path):
    async def scenario():
        g = Grappe(tmp_path, n=1)
        await g.demarrer("r1")
        await g.attendre_leader()
        await g.requete("r1", "PUT", "/collecteurs/yao@example.com", json={"nom": "Yao", "mot_de_passe": "provisoire1"})
        codes = [(await g.requete("r1", "POST", "/connexion", headers={},
                                  json={"email": "yao@example.com", "mot_de_passe": "x"})).status_code for _ in range(6)]
        assert codes == [401] * 5 + [429]
        await g.arreter("r1")

    lancer(scenario())
