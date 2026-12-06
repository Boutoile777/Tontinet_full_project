"""Portail membre (RG6, RG7) : activation par téléphone + NPI, lecture seule,
identifiants MQTT limités à ses propres sujets."""
from __future__ import annotations

from test_grappe import Grappe, cotisation, lancer


def test_portail_membre(tmp_path):
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        await g.attendre_leader()
        r = await g.requete("r1", "PUT", "/tontines/zogbo",
                            json={"nom": "Femmes de Zogbo", "montant": 2000, "nb_membres": 2})
        assert r.status_code == 200, r.text
        for i, (mid, npi) in enumerate([("awa", "1234567890"), ("fatou", "2222222222")]):
            r = await g.requete("r2", "PUT", f"/tontines/zogbo/membres/{mid}",
                                json={"nom": "Hounkpatin", "prenom": mid.capitalize(),
                                      "telephone": f"01 97 00 00 0{i}", "npi": npi})
            assert r.status_code == 200, r.text
        await g.attendre(lambda: all(len(rep.registre.membres("zogbo")) == 2 for rep in g.repliques.values()),
                         message="fiches répliquées")
        r = await g.requete("r1", "PUT", "/tontines/zogbo/lancement", json={"ordre": ["fatou", "awa"]})
        assert r.status_code == 200, r.text

        # Activation : mauvais NPI refusé, puis téléphone (autre format) + bon NPI
        sans = {"headers": {}}
        r = await g.requete("r3", "POST", "/membres/activation", **sans,
                            json={"telephone": "0197000000", "npi": "9999999999", "mot_de_passe": "Awa-2026!"})
        assert r.status_code == 401
        r = await g.requete("r3", "POST", "/membres/activation", **sans,
                            json={"telephone": "01-97-00-00-00", "npi": "1234567890", "mot_de_passe": "Awa-2026!"})
        assert r.status_code == 200, r.text
        h = {"Authorization": f"Bearer {r.json()['acces']}"}
        # Une seule activation : ensuite, connexion avec le mot de passe
        r = await g.requete("r1", "POST", "/membres/activation", **sans,
                            json={"telephone": "0197000000", "npi": "1234567890", "mot_de_passe": "autre-mdp"})
        assert r.status_code == 409
        await g.attendre(lambda: all("membre:0197000000" in rep.machine.comptes for rep in g.repliques.values()),
                         message="compte membre répliqué")
        r = await g.requete("r2", "POST", "/membres/connexion", **sans,
                            json={"telephone": "0197000000", "mot_de_passe": "Awa-2026!"})
        assert r.status_code == 200, r.text

        # Lecture seule : rien des collecteurs ni de l'organisatrice
        c = cotisation("awa", montant=2000)
        assert (await g.requete("r1", "PUT", "/cotisations/x", headers=h, json=c)).status_code == 403
        assert (await g.requete("r1", "GET", "/tontines", headers=h)).status_code == 403
        assert (await g.requete("r1", "GET", "/tontines/zogbo", headers=h)).status_code == 403
        assert (await g.requete("r1", "GET", "/collecteurs")).json() == []  # pas dans la liste des collecteurs

        # Une cotisation saisie par le collecteur (ici l'organisatrice) apparaît chez le membre
        assert (await g.requete("r1", "PUT", "/cotisations/c-awa-1", json=c)).status_code == 200
        await g.attendre(lambda: "c-awa-1" in g.repliques["r3"].registre.cotisations, message="cotisation")
        r = await g.requete("r3", "GET", "/membre/moi", headers=h)
        assert r.status_code == 200, r.text
        moi = r.json()
        assert moi["telephone"].endswith("0000") and "0197" not in moi["telephone"]
        [t] = moi["tontines"]
        assert t["id"] == "zogbo" and t["membre"] == "awa" and t["mon_tour"] == 2
        assert t["tours"][0]["beneficiaire_nom"] == "Fatou Hounkpatin"
        assert t["tours"][0]["j_ai_paye"] is True
        assert [x["id"] for x in t["cotisations"]] == ["c-awa-1"]

        # MQTT : identifiants propres au membre, limités à SES sujets
        mqtt = moi["mqtt"]
        assert mqtt["utilisateur"] == "membre-0197000000"
        assert sorted(mqtt["sujets"]) == ["tontinet/zogbo/membres/awa", "tontinet/zogbo/membres/awa/mon-tour",
                                          "tontinet/zogbo/tours/+/beneficiaire"]
        assert t["payes_tour_courant"] == 1 and t["solde_tour_courant"] == 2000
        assert t["mes_infos"]["prenom"] == "Awa" and "1234567890" not in str(t["mes_infos"])

        # « C'est votre tour » : publié par le leader au début du tour 1 (bénéficiaire : fatou), retenu
        def publies():
            return [m for rep in g.repliques.values() for m in rep.notifieur.publies]
        await g.attendre(lambda: any(s == "tontinet/zogbo/membres/fatou/mon-tour" for s, _ in publies()),
                         message="votre_tour publié")
        [(_, msg)] = [(s, m) for s, m in publies() if s == "tontinet/zogbo/membres/fatou/mon-tour"][:1]
        assert msg["type"] == "votre_tour" and msg["tour"] == 1 and msg["montant"] == 4000

        # « Fiche modifiée » : seulement les noms des champs, jamais le numéro (RG7)
        fiche = (await g.requete("r2", "GET", "/tontines/zogbo/membres/awa")).json()
        r = await g.requete("r2", "PUT", "/tontines/zogbo/membres/awa",
                            json={"nom": "Hounkpatin", "prenom": "Awa", "telephone": "0197555555",
                                  "contexte": fiche["contexte"]})
        assert r.status_code == 200, r.text
        [modif] = [m for s, m in g.repliques["r2"].notifieur.publies
                   if s == "tontinet/zogbo/membres/awa" and m["type"] == "fiche_modifiee"]
        assert modif["champs"] == ["téléphone"] and "0197555555" not in str(modif)
        assert g.repliques["r3"].notifieur.autorisations["membre-0197000000"] == (mqtt["mot_de_passe"],
                                                                                   mqtt["sujets"])
        # Le mot de passe MQTT change avec la déconnexion (génération du compte)
        assert (await g.requete("r3", "POST", "/deconnexion", headers=h)).status_code == 200
        await g.attendre(lambda: all(rep.machine.comptes["membre:0197000000"]["generation"] == 1
                                     for rep in g.repliques.values()), message="révocation")
        assert (await g.requete("r3", "GET", "/membre/moi", headers=h)).status_code == 401
        assert g.repliques["r1"].auth.acces_mqtt("0197000000")[1] != mqtt["mot_de_passe"]

        # Un collecteur n'utilise pas le portail membre
        r = await g.requete("r1", "GET", "/membre/moi")
        assert r.status_code == 403
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def test_activation_limitee(tmp_path):
    """5 NPI faux en 5 minutes : 429 (on ne devine pas un NPI par essais)."""
    async def scenario():
        g = Grappe(tmp_path, n=1)
        await g.demarrer("r1")
        await g.attendre_leader()
        for _ in range(5):
            r = await g.requete("r1", "POST", "/membres/activation", headers={},
                                json={"telephone": "0197", "npi": "0000000000", "mot_de_passe": "12345678"})
            assert r.status_code == 401
        r = await g.requete("r1", "POST", "/membres/activation", headers={},
                            json={"telephone": "0197", "npi": "0000000000", "mot_de_passe": "12345678"})
        assert r.status_code == 429
        await g.arreter("r1")

    lancer(scenario())
