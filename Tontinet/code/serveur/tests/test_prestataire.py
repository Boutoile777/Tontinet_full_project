"""Le prestataire simulé doit survivre à un redémarrage sans oublier ses clés d'idempotence."""
import asyncio
import sys
from pathlib import Path

import httpx

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "prestataire"))
import prestataire as presta  # noqa: E402


def vider():
    for d in (presta.caisses, presta.portefeuilles, presta.operations):
        d.clear()
    presta.bloques.clear()
    presta.journal.clear()


async def put(chemin, corps):
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=presta.app), base_url="http://p") as c:
        return await c.put(chemin, json=corps)


def test_redemarrage_ne_fait_pas_payer_deux_fois(tmp_path, monkeypatch):
    monkeypatch.setattr(presta, "FICHIER", str(tmp_path / "prestataire.json"))
    vider()

    async def scenario():
        await put("/depots/t-1-depot", {"tontine": "t", "montant": 6000})
        r = await put("/virements/t-1-virement", {"tontine": "t", "beneficiaire": "rachida", "montant": 6000})
        assert r.json()["rejoue"] is False

        # Panne du prestataire juste après le virement : la mémoire est perdue…
        vider()
        presta._charger()  # … et l'état est relu au redémarrage

        # Le leader n'a pas reçu la réponse : il rejoue avec la même clé
        r = await put("/virements/t-1-virement", {"tontine": "t", "beneficiaire": "rachida", "montant": 6000})
        assert r.status_code == 200 and r.json()["rejoue"] is True
        r = await put("/depots/t-1-depot", {"tontine": "t", "montant": 6000})
        assert r.json()["rejoue"] is True

    asyncio.run(scenario())
    assert presta.portefeuilles["rachida"] == 6000  # payée une seule fois
    assert presta.caisses["t"] == 0
    vider()


def test_sans_fichier_etat_en_memoire(monkeypatch):
    monkeypatch.setattr(presta, "FICHIER", "")
    vider()
    presta._sauver()  # ne fait rien, ne plante pas
    presta._charger()
    assert presta.operations == {}
