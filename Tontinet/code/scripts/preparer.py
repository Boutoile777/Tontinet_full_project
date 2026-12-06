#!/usr/bin/env python3
"""Données de départ propres : une tontine, un collecteur, dix membres inscrits.

Remet la grappe à zéro (docker compose down -v / up -d), puis crée :
  - la tontine « Femmes de Zogbo » (10 membres, 2 000 F par semaine) ;
  - le collecteur Koffi (koffi@gmail.com, mot de passe provisoire koffi-provisoire,
    à changer à la première connexion dans l'application) ;
  - dix membres complets (nom, prénom, âge, téléphone, NPI, quartier, profession),
    chacun avec son règlement lu et signé (version, empreinte du texte, signature).

Aucune cotisation. La tontine n'est pas lancée : l'organisatrice la lance depuis le
tableau de bord (ou ajouter --lancer). Depuis code/ :  python3 scripts/preparer.py
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import math
import struct
import sys
import uuid
import zlib

from demo_j2 import NGINX, REPLIQUES, attendre, compose, leader
from demo_j4 import requete

TONTINE, NOM_TONTINE, MONTANT, FREQUENCE = "femmes-zogbo", "Femmes de Zogbo", 2000, "HEBDOMADAIRE"
KOFFI = "koffi@gmail.com"
# identifiant : (prénom, nom, âge, quartier, profession)
MEMBRES = {
    "rachida": ("Rachida", "Bello", 41, "Zogbo", "commerçante"),
    "awa": ("Awa", "Sanni", 34, "Zogbo", "couturière"),
    "fatou": ("Fatou", "Diallo", 29, "Fidjrossè", "coiffeuse"),
    "aicha": ("Aïcha", "Moussa", 38, "Zogbo", "vendeuse de vivriers"),
    "mariam": ("Mariam", "Yessoufou", 45, "Agla", "restauratrice"),
    "nafi": ("Nafi", "Traoré", 31, "Zogbo", "revendeuse de tissus"),
    "adjoa": ("Adjoa", "Mensah", 36, "Vèdoko", "institutrice"),
    "kossiwa": ("Kossiwa", "Akakpo", 27, "Zogbo", "étudiante"),
    "bintou": ("Bintou", "Kone", 50, "Agla", "teinturière"),
    "edwige": ("Edwige", "Houngbo", 33, "Fidjrossè", "infirmière"),
}


# ------------------------------------------------------------ règlement (comme l'application)
def francs(n: int) -> str:
    """Même format que l'application (espace fine insécable), pour la même empreinte."""
    return f"{n:,}".replace(",", " ") + " F"


def texte_reglement() -> str:
    """Texte de app_flutter/lib/reglement.dart, complété avec cette tontine (version 1)."""
    m, n, f = francs(MONTANT), len(MEMBRES), "chaque semaine"
    articles = [
        ("1. Objet", [f"La tontine « {NOM_TONTINE} » réunit {n} membres. Chacun verse {m} {f}.",
                      "À chaque tour, un seul membre reçoit la cagnotte. L'ordre des bénéficiaires est fixé par l'organisatrice avant le lancement."]),
        ("2. Ce que je m'engage à faire", [f"Verser {m} à chaque tour, jusqu'au dernier, y compris après avoir reçu la cagnotte.",
                                           "Payer en espèces au collecteur désigné, et lui demander le code du reçu.",
                                           "Prévenir le collecteur si je change de numéro de téléphone ou de quartier.",
                                           "Respecter l'ordre des bénéficiaires."]),
        ("3. Ce qui est interdit", ["Quitter la tontine avant la fin sans l'accord de l'organisatrice.",
                                    "Remettre ma cotisation à une autre personne que le collecteur désigné.",
                                    "Donner une fausse identité, un faux NPI ou le numéro de quelqu'un d'autre.",
                                    "Demander à changer de tour une fois la tontine lancée, sauf accord de l'organisatrice."]),
        ("4. Retards", ["La cagnotte d'un tour n'est versée que lorsque toutes les cotisations sont reçues : un retard pénalise tous les membres.",
                        "Les mesures en cas de retard répété sont décidées par l'organisatrice."]),
        ("5. Versement", ["Dès que le tour est complet, la cagnotte est versée automatiquement, une seule fois, au bénéficiaire.",
                          "Chaque membre est prévenu de l'enregistrement de sa cotisation et du nom du bénéficiaire."]),
        ("6. Données personnelles", ["Mon nom, mon téléphone, mon NPI, mon quartier et ma profession servent uniquement à la tontine.",
                                     "Ils circulent chiffrés ; mon numéro et mon NPI ne sont jamais affichés en entier."]),
        ("7. Désaccords", ["En cas de désaccord ou d'erreur, le collecteur prévient l'organisatrice, qui tranche."]),
    ]
    lignes = [f"Règlement intérieur — {NOM_TONTINE} (version 1)"]
    for titre, points in articles:
        lignes += [titre, *(f"- {p}" for p in points)]
    return "\n".join(lignes)


def signature(graine: int, l: int = 360, h: int = 120) -> str:
    """Un paraphe tracé au doigt (courbe propre à chaque membre), en PNG base64."""
    pix = [[255] * l for _ in range(h)]
    a, b, c = 2 + graine % 3, 3 + graine % 4, 0.6 + 0.1 * (graine % 5)
    for k in range(4000):
        t = k / 4000
        x = 25 + t * (l - 50) + 18 * math.sin(2 * math.pi * a * t)
        y = h / 2 + 32 * math.sin(2 * math.pi * b * t + c) * math.cos(math.pi * t)
        for dx in (0, 1):
            for dy in (0, 1):
                xi, yi = int(x) + dx, int(y) + dy
                if 0 <= xi < l and 0 <= yi < h:
                    pix[yi][xi] = 30
    brut = b"".join(b"\x00" + bytes(ligne) for ligne in pix)

    def bloc(t: bytes, d: bytes) -> bytes:
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    png = (b"\x89PNG\r\n\x1a\n" + bloc(b"IHDR", struct.pack(">IIBBBBB", l, h, 8, 0, 0, 0, 0))
           + bloc(b"IDAT", zlib.compress(brut, 9)) + bloc(b"IEND", b""))
    return base64.b64encode(png).decode()


def verifier(code: int, corps: dict, quoi: str):
    if code != 200:
        print(f"\033[31m{quoi} : {code} {corps}\033[0m")
        sys.exit(1)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--lancer", action="store_true", help="lancer aussi la tontine (ordre d'inscription)")
    a = p.parse_args()

    print("Remise à zéro des données (docker compose down -v / up -d)…")
    compose("down", "-v")
    compose("up", "-d")
    if not attendre(lambda: all(requete("GET", f"{u}/sante", delai=1)[0] == 200 for u in REPLIQUES.values())
                    and requete("GET", f"{NGINX}/sante", delai=1)[0] == 200, 90, "grappe prête"):
        sys.exit(1)
    attendre(lambda: leader() is not None, 20, "élection")

    verifier(*requete("PUT", f"{NGINX}/tontines/{TONTINE}", {"nom": NOM_TONTINE, "montant": MONTANT,
             "nb_membres": len(MEMBRES), "frequence": FREQUENCE}), "tontine")
    verifier(*requete("PUT", f"{NGINX}/collecteurs/{KOFFI}", {"nom": "Koffi Agbo", "tontines": [TONTINE],
             "mot_de_passe": "koffi-provisoire"}), "collecteur")

    texte = texte_reglement()
    empreinte = hashlib.sha256(texte.encode()).hexdigest()
    for i, (mid, (prenom, nom, age, quartier, profession)) in enumerate(MEMBRES.items()):
        verifier(*requete("PUT", f"{NGINX}/tontines/{TONTINE}/membres/{mid}", {
            "nom": nom, "prenom": prenom, "age": age, "telephone": f"+2290197{i:06d}", "npi": f"20260{i:05d}",
            "quartier": quartier, "profession": profession, "collecteur": KOFFI}), f"fiche {mid}")
        verifier(*requete("PUT", f"{NGINX}/engagements/{uuid.uuid4()}", {
            "tontine": TONTINE, "membre": mid, "reglement_version": "1", "reglement_empreinte": empreinte,
            "signature_png": signature(i), "collecteur": KOFFI,
            "signe_le": f"2026-12-0{1 + i % 5}T{9 + i % 8:02d}:15:00"}), f"signature {mid}")

    print(f"  tontine « {NOM_TONTINE} » : {len(MEMBRES)} membres × {francs(MONTANT)}, chaque semaine")
    print(f"  collecteur : {KOFFI} (mot de passe provisoire koffi-provisoire)")
    print(f"  membres inscrits, règlement signé : {', '.join(v[0] for v in MEMBRES.values())}")
    print("  portail membre : téléphone +2290197000000 et NPI 2026000000 (Rachida), +…001 / …001 (Awa)…")
    if a.lancer:
        code, corps = requete("PUT", f"{NGINX}/tontines/{TONTINE}/lancement", {"ordre": list(MEMBRES)})
        verifier(code, corps, "lancement")
        print(f"  tontine lancée ; ordre : {', '.join(corps.get('ordre', []))}")
    else:
        print("  pas encore lancée : la lancer depuis le tableau de bord (https://localhost:8443/tableau/)")


if __name__ == "__main__":
    main()
