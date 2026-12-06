"""Adaptateur sortant vers le prestataire de paiement simulé.

Utilisé seulement par le leader, pendant la saga du versement : dépôt des
espèces collectées sur la caisse de la tontine, puis virement au bénéficiaire.

Chaque appel porte une clé d'idempotence dans l'URL (PUT /…/{cle}) : on peut
le réémettre après un délai dépassé sans risquer de payer deux fois. C'est ce
qui permet à un nouveau leader de reprendre une saga là où l'ancien s'est
arrêté.
"""
from __future__ import annotations

import httpx


class ErreurTransitoire(Exception):
    """Réseau, délai dépassé, 5xx : réessayer plus tard (même clé)."""


class ErreurDefinitive(Exception):
    """4xx : le prestataire refuse (fonds insuffisants, portefeuille bloqué…)."""


class ClientPaiement:
    def __init__(self, url: str, delai: float = 5.0, transport=None, verify=True):
        # verify : contexte TLS qui connaît l'AC du projet (HTTPS vers le prestataire, RG7)
        self.client = httpx.AsyncClient(base_url=url, timeout=delai, transport=transport, verify=verify)

    async def _put(self, chemin: str, corps: dict) -> dict:
        try:
            r = await self.client.put(chemin, json=corps)
        except httpx.HTTPError as e:
            raise ErreurTransitoire(f"prestataire injoignable : {e!r}")
        if r.status_code >= 500:
            raise ErreurTransitoire(f"prestataire {r.status_code}")
        if r.status_code >= 400:
            raise ErreurDefinitive(r.json().get("detail", r.text))
        return r.json()

    async def deposer_especes(self, cle: str, tontine: str, montant: int):
        return await self._put(f"/depots/{cle}", {"tontine": tontine, "montant": montant})

    async def virer(self, cle: str, tontine: str, beneficiaire: str, montant: int):
        return await self._put(f"/virements/{cle}", {
            "tontine": tontine, "beneficiaire": beneficiaire, "montant": montant,
        })

    async def fermer(self):
        await self.client.aclose()
