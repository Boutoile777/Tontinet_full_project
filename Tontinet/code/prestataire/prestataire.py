"""Prestataire de paiement simulé — système externe qui exécute le versement (RG5).

Il tient :
  - une caisse électronique par tontine ;
  - un portefeuille par membre (identifié par son identifiant de membre).

Il n'est appelé que par le leader TontiNet, pendant la saga du versement :
  PUT /depots/{cle}      dépôt des espèces collectées sur la caisse (simulé :
                         on suppose que le collecteur a remis les billets)
  PUT /virements/{cle}   virement de la caisse vers le portefeuille du bénéficiaire

Toutes les écritures sont idempotentes par clé (PUT /…/{cle}) : rejouer une
requête renvoie le résultat déjà obtenu, sans débiter deux fois. Seuls les
succès sont mémorisés : un refus peut être retenté plus tard.

État durable : si PRESTATAIRE_ETAT désigne un fichier, tout l'état (caisses,
portefeuilles, clés d'idempotence, journal) y est écrit AVANT chaque réponse.
Sinon, un redémarrage au milieu d'un versement ferait oublier les clés : le
leader rejouerait le virement avec la même clé et serait payé deux fois.

Endpoint de simulation :
  PUT /portefeuilles/{membre}/blocage   bloquer/débloquer un portefeuille (tester la compensation)
"""
from __future__ import annotations

import json
import logging
import os
import uuid

from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

log = logging.getLogger("prestataire")
logging.basicConfig(level=logging.INFO, format="%(asctime)s prestataire  %(message)s", datefmt="%H:%M:%S")

app = FastAPI(title="Prestataire de paiement simulé")

caisses: dict[str, int] = {}
portefeuilles: dict[str, int] = {}
bloques: set[str] = set()
operations: dict[str, dict] = {}  # clé d'idempotence -> résultat
journal: list[dict] = []

FICHIER = os.environ.get("PRESTATAIRE_ETAT", "")  # vide : état en mémoire seulement (tests)


def _sauver():
    """Écriture atomique : fichier temporaire, fsync, puis renommage."""
    if not FICHIER:
        return
    etat = {"caisses": caisses, "portefeuilles": portefeuilles, "bloques": sorted(bloques),
            "operations": operations, "journal": journal}
    temporaire = FICHIER + ".tmp"
    with open(temporaire, "w") as f:
        json.dump(etat, f, ensure_ascii=False)
        f.flush()
        os.fsync(f.fileno())
    os.replace(temporaire, FICHIER)


def _charger():
    if not FICHIER or not os.path.exists(FICHIER):
        return
    with open(FICHIER) as f:
        etat = json.load(f)
    caisses.clear(); caisses.update(etat["caisses"])
    portefeuilles.clear(); portefeuilles.update(etat["portefeuilles"])
    bloques.clear(); bloques.update(etat["bloques"])
    operations.clear(); operations.update(etat["operations"])
    journal.clear(); journal.extend(etat["journal"])
    log.info("état rechargé : %d opérations déjà effectuées", len(operations))


_charger()


class DepotIn(BaseModel):
    tontine: str
    montant: int


class VirementIn(BaseModel):
    tontine: str
    beneficiaire: str
    montant: int


class BlocageIn(BaseModel):
    bloque: bool


def _tracer(**evt):
    journal.append(evt)
    log.info(json.dumps(evt, ensure_ascii=False))


@app.put("/depots/{cle}")
async def deposer(cle: str, d: DepotIn):
    """Dépôt des espèces collectées sur la caisse de la tontine."""
    if cle in operations:
        return {**operations[cle], "rejoue": True}
    caisses[d.tontine] = caisses.get(d.tontine, 0) + d.montant
    res = {"reference": "DEP-" + uuid.uuid4().hex[:10].upper(), "caisse": caisses[d.tontine]}
    operations[cle] = res
    _tracer(op="depot", cle=cle, montant=d.montant, caisse=caisses[d.tontine])
    _sauver()  # avant de répondre
    return {**res, "rejoue": False}


@app.put("/virements/{cle}")
async def virer(cle: str, v: VirementIn):
    """Débite la caisse de la tontine et crédite le portefeuille du bénéficiaire (atomique ici)."""
    if cle in operations:
        return {**operations[cle], "rejoue": True}
    if v.beneficiaire in bloques:
        _tracer(op="virement_refuse", cle=cle, raison="portefeuille bloqué")
        raise HTTPException(422, f"portefeuille de {v.beneficiaire} bloqué")
    if caisses.get(v.tontine, 0) < v.montant:
        _tracer(op="virement_refuse", cle=cle, raison="fonds insuffisants")
        raise HTTPException(422, f"fonds insuffisants dans la caisse de {v.tontine}")
    caisses[v.tontine] -= v.montant
    portefeuilles[v.beneficiaire] = portefeuilles.get(v.beneficiaire, 0) + v.montant
    res = {"reference": "VIR-" + uuid.uuid4().hex[:10].upper(), "caisse": caisses[v.tontine]}
    operations[cle] = res
    _tracer(op="virement", cle=cle, beneficiaire=v.beneficiaire, montant=v.montant, caisse=caisses[v.tontine])
    _sauver()  # avant de répondre
    return {**res, "rejoue": False}


@app.put("/portefeuilles/{membre}/blocage")
async def bloquer(membre: str, b: BlocageIn):
    (bloques.add if b.bloque else bloques.discard)(membre)
    _sauver()
    return {"membre": membre, "bloque": b.bloque}


@app.get("/caisses/{tontine}")
async def lire_caisse(tontine: str):
    return {"tontine": tontine, "solde": caisses.get(tontine, 0)}


@app.get("/portefeuilles/{membre}")
async def lire_portefeuille(membre: str):
    return {"membre": membre, "solde": portefeuilles.get(membre, 0), "bloque": membre in bloques}


@app.get("/journal")
async def lire_journal():
    return journal
