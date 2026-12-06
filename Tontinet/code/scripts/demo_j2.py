#!/usr/bin/env python3
"""Démonstration du jalon J2 — scénario « Femmes de Zogbo » (document de clarification).

Prérequis : `docker compose up -d --build` lancé depuis le dossier code/.
Aucune dépendance : bibliothèque standard uniquement.

    python3 scripts/demo_j2.py                 # enchaîne tout (~1 min)
    python3 scripts/demo_j2.py --pas-a-pas     # attend Entrée entre les étapes (soutenance)
    python3 scripts/demo_j2.py --leader        # ajoute la panne du leader
    python3 scripts/demo_j2.py --conflit       # ajoute deux modifications concurrentes d'une fiche
    python3 scripts/demo_j2.py --garder        # ne pas réinitialiser les données avant

Ce que la démonstration montre (consigne J2) :
  1. des cotisations enregistrées sur deux répliques différentes ;
  2. une réplique arrêtée pendant la collecte ;
  3. sa relance, puis la convergence des soldes sur les trois répliques ;
  + l'idempotence (une cotisation renvoyée n'est comptée qu'une fois),
  + une collecte hors connexion rejouée plus tard (toutes les cotisations sont en espèces),
  + le versement automatique, une seule fois, par le leader ;
  + (--conflit) deux collecteurs modifient la même fiche hors connexion :
    versions vectorielles concurrentes, conflit visible, réglé par l'organisatrice.
"""
from __future__ import annotations

import argparse
import json
import os
import ssl
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

REPLIQUES = {"r1": "https://localhost:8001", "r2": "https://localhost:8002", "r3": "https://localhost:8003"}
NGINX = "https://localhost:8443"
PRESTATAIRE = "https://localhost:9000"
TONTINE = "femmes-zogbo"
MONTANT = 2000
# Le collecteur est identifié par son adresse e-mail.
COLLECTEUR = "koffi@gmail.com"
MEMBRES = ["rachida", "awa", "fatou", "aicha", "mariam", "nafi", "adjoa", "kossiwa", "bintou", "edwige"]
DOSSIER = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Tout passe en HTTPS (RG7) : on vérifie les certificats avec l'AC du projet.
TLS = ssl.create_default_context(cafile=os.path.join(DOSSIER, "tls", "ca.crt"))
# Le script joue l'organisatrice (TP7 : toute requête est authentifiée). Même
# valeur que dans docker-compose.yml ; à changer hors du laboratoire.
CLE_ORGANISATRICE = os.environ.get("CLE_ORGANISATRICE", "organisatrice-labo")

G, J, R, B, X = "\033[32m", "\033[33m", "\033[31m", "\033[1m", "\033[0m"
PAS_A_PAS = False


# ------------------------------------------------------------ outils
def http(methode: str, url: str, corps: dict | None = None, delai: float = 8) -> tuple[int, dict]:
    donnees = json.dumps(corps).encode() if corps is not None else None
    req = urllib.request.Request(url, data=donnees, method=methode, headers={"Content-Type": "application/json",
                                                                                   "X-Cle-Organisatrice": CLE_ORGANISATRICE})
    try:
        with urllib.request.urlopen(req, timeout=delai, context=TLS) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")
    except (urllib.error.URLError, ConnectionError, TimeoutError) as e:
        return 0, {"erreur": str(e)}


def compose(*args: str):
    subprocess.run(["docker", "compose", *args], cwd=DOSSIER, check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def etape(titre: str):
    print(f"\n{B}=== {titre} ==={X}")
    if PAS_A_PAS:
        input(f"{J}[Entrée pour continuer]{X}")


def attendre(condition, delai: float = 30, message: str = ""):
    fin = time.time() + delai
    while time.time() < fin:
        if condition():
            return True
        time.sleep(0.3)
    print(f"{R}délai dépassé : {message}{X}")
    return False


def etats() -> dict[str, dict]:
    return {rid: http("GET", f"{url}/etat", delai=2)[1] for rid, url in REPLIQUES.items()}


def afficher_grappe():
    for rid, e in etats().items():
        if "role" in e:
            couleur = G if e["role"] == "LEADER" else ""
            print(f"  {rid}: {couleur}{e['role']:8}{X} terme={e['terme']:<3} leader={e['leader']}  "
                  f"cotisations={e['cotisations']}  journal={e['dernier_index']} (validé {e['commit']})")
        else:
            print(f"  {rid}: {R}INJOIGNABLE{X}")


def leader() -> str | None:
    for rid, e in etats().items():
        if e.get("role") == "LEADER":
            return rid
    return None


def soldes(tour: int = 1) -> dict[str, int | None]:
    res = {}
    for rid, url in REPLIQUES.items():
        code, corps = http("GET", f"{url}/tontines/{TONTINE}/tours/{tour}/solde", delai=2)
        res[rid] = corps.get("solde") if code == 200 else None
    return res


def afficher_soldes(tour: int = 1):
    s = soldes(tour)
    vivants = {v for v in s.values() if v is not None}
    couleur = G if len(vivants) == 1 else J
    print("  solde du tour %d : " % tour + "   ".join(
        f"{rid}={couleur}{v} F{X}" if v is not None else f"{rid}={R}—{X}" for rid, v in s.items()))
    return s


def cotiser(rid: str, membre: str, ident: str | None = None) -> str:
    ident = ident or str(uuid.uuid4())
    code, corps = http("PUT", f"{REPLIQUES[rid]}/cotisations/{ident}", {
        "tontine": TONTINE, "tour": 1, "membre": membre, "montant": MONTANT, "collecteur": COLLECTEUR,
        "cree_le": time.strftime("%Y-%m-%dT%H:%M:%S"),
    })
    statut = f"{J}doublon : non recompté{X}" if corps.get("doublon") else "nouvelle"
    if code != 200:
        statut = f"{R}{code} {corps.get('detail')}{X}"
    print(f"  PUT /cotisations/{ident[:8]}… → {rid}  {membre:8} {MONTANT} F  [{statut}]  "
          f"solde vu par {rid} : {corps.get('solde_tour')}")
    return ident


def afficher_versions(fiche: dict):
    for v in fiche.get("versions", []):
        print(f"    - tél. {v['telephone']}  écrit par {v['auteur']:<13} version {v['version']}")


def demo_conflit():
    chemin = f"/tontines/{TONTINE}/membres/awa"
    etape("Bonus. Koffi et Yao changent HORS CONNEXION le numéro d'Awa (horloges vectorielles)")
    lu = http("GET", REPLIQUES["r1"] + chemin)[1]
    print(f"  fiche lue par les deux collecteurs : contexte {lu['contexte']}")
    for rid, auteur, tel in (("r1", COLLECTEUR, "+22901971111"), ("r2", "yao", "+22901962222")):
        code, corps = http("PUT", REPLIQUES[rid] + chemin,
                           {"nom": "Awa", "telephone": tel, "collecteur": COLLECTEUR, "auteur": auteur,
                            "contexte": lu["contexte"]})
        print(f"  {auteur:5} → {rid} : {code} {corps.get('statut')}")
    attendre(lambda: http("GET", f"{REPLIQUES['r3']}/tontines/{TONTINE}/conflits")[1].get("membres"),
             10, "détection du conflit")
    fiche = http("GET", REPLIQUES["r3"] + chemin)[1]
    print(f"  r3, après anti-entropie : en_conflit = {R if fiche['en_conflit'] else G}{fiche['en_conflit']}{X}"
          f" (vecteurs incomparables : aucune saisie perdue)")
    afficher_versions(fiche)
    code, corps = http("PUT", NGINX + chemin, {"nom": "Awa", "telephone": "+22901962222", "collecteur": COLLECTEUR,
                                               "auteur": "organisatrice", "contexte": fiche["contexte"]})
    print(f"  l'organisatrice tranche avec le contexte {fiche['contexte']} → {code} {corps.get('statut')}")
    attendre(lambda: all(not http("GET", u + chemin)[1].get("en_conflit", True) for u in REPLIQUES.values()),
             10, "règlement répliqué")
    fiche = http("GET", REPLIQUES["r1"] + chemin)[1]
    print(f"  r1 : en_conflit = {G}{fiche['en_conflit']}{X} ; sa version succède aux deux")
    afficher_versions(fiche)


# ------------------------------------------------------------ scénario
def main():
    global PAS_A_PAS
    p = argparse.ArgumentParser()
    p.add_argument("--pas-a-pas", action="store_true")
    p.add_argument("--leader", action="store_true", help="simuler aussi la panne du leader")
    p.add_argument("--conflit", action="store_true", help="montrer aussi un conflit de fiche (horloges vectorielles)")
    p.add_argument("--garder", action="store_true", help="ne pas réinitialiser les données")
    a = p.parse_args()
    PAS_A_PAS = a.pas_a_pas

    if not a.garder:
        print("Réinitialisation des données (docker compose down -v / up -d)…")
        compose("down", "-v")
        compose("up", "-d")
    if not attendre(lambda: all(http("GET", f"{u}/sante", delai=1)[0] == 200 for u in REPLIQUES.values()),
                    60, "répliques prêtes"):
        sys.exit(1)
    attendre(lambda: leader() is not None, 20, "élection")

    etape("0. La grappe : trois répliques, un leader élu par Raft")
    afficher_grappe()

    etape("Jour 1-2. Création (via r2, relayée au leader), inscriptions sur r1 et r2, lancement")
    code, corps = http("PUT", f"{REPLIQUES['r2']}/tontines/{TONTINE}",
                       {"nom": "Femmes de Zogbo", "montant": MONTANT, "nb_membres": len(MEMBRES)})
    print(f"  PUT /tontines/{TONTINE} sur r2 → {code} {corps}")
    code, _ = http("PUT", f"{NGINX}/collecteurs/{COLLECTEUR}",
                   {"nom": "Koffi Agbo", "tontines": [TONTINE], "mot_de_passe": "koffi-provisoire"})
    print(f"  PUT /collecteurs/{COLLECTEUR} (compte du collecteur, mot de passe provisoire) → {code}")
    for i, m in enumerate(MEMBRES):
        rid = "r1" if i % 2 == 0 else "r2"
        http("PUT", f"{REPLIQUES[rid]}/tontines/{TONTINE}/membres/{m}",
             {"nom": m.capitalize(), "telephone": f"+2290197{i:06d}", "npi": f"20260{i:05d}",
              "collecteur": COLLECTEUR})
    print(f"  {len(MEMBRES)} membres inscrits (pairs sur r1, impairs sur r2)")
    print(f"  portail membre : téléphone +2290197000000, NPI 2026000000 → {MEMBRES[0]}")
    code, corps = http("PUT", f"{NGINX}/tontines/{TONTINE}/lancement", {"ordre": MEMBRES})
    print(f"  PUT /tontines/{TONTINE}/lancement → {code} ; ordre : {', '.join(corps.get('ordre', []))}")

    if a.conflit:
        demo_conflit()

    etape("Jour 3. Collecte sur DEUX répliques différentes, et une réémission")
    ids = [cotiser("r1", m) for m in MEMBRES[2:5]]
    ids += [cotiser("r2", m) for m in MEMBRES[5:8]]
    print("  … la réponse de la première s'est « perdue » : le téléphone la renvoie, à r2 cette fois")
    cotiser("r2", MEMBRES[2], ident=ids[0])
    attendre(lambda: set(soldes().values()) == {6 * MONTANT}, 10, "convergence")
    afficher_soldes()

    etape("Jour 4. Awa paie Koffi en espèces, SANS RÉSEAU ; envoi au retour du réseau (via Nginx)")
    ident = str(uuid.uuid4())
    print(f"  10 h : cotisation {ident[:8]}… gardée sur le téléphone de Koffi (« 1 en attente »)")
    afficher_soldes()
    print("  17 h : le réseau revient, l'application envoie sa file d'attente")
    code, corps = http("PUT", f"{NGINX}/cotisations/{ident}", {
        "tontine": TONTINE, "tour": 1, "membre": "awa", "montant": MONTANT, "collecteur": COLLECTEUR,
        "cree_le": time.strftime("%Y-%m-%dT10:00:00")})
    print(f"  PUT /cotisations/{ident[:8]}… → {code}, reçue par {corps.get('replique')} via Nginx")
    attendre(lambda: set(soldes().values()) == {7 * MONTANT}, 10, "convergence")
    afficher_soldes()

    etape("Jour 5. PANNE : r3 s'arrête pendant la collecte")
    compose("stop", "r3")
    afficher_grappe()
    cotiser("r1", MEMBRES[8])
    cotiser("r2", MEMBRES[9])
    time.sleep(1.5)
    afficher_soldes()
    print("  → la collecte continue sur r1 et r2 ; r3 ne voit rien")

    etape("Relance de r3 : il rattrape seul (anti-entropie + journal Raft)")
    compose("start", "r3")
    attendre(lambda: set(soldes().values()) == {9 * MONTANT}, 30, "rattrapage de r3")
    afficher_soldes()
    afficher_grappe()

    if a.leader:
        etape("Bonus. PANNE DU LEADER")
        ancien = leader()
        compose("stop", ancien)
        print(f"  {ancien} (leader) arrêté…")
        attendre(lambda: leader() not in (None, ancien), 15, "nouvelle élection")
        afficher_grappe()
        compose("start", ancien)
        attendre(lambda: len({e.get("leader") for e in etats().values()} - {None}) == 1
                 and all(e.get("leader") for e in etats().values()), 30, "retour de l'ancien leader")
        print(f"  {ancien} est revenu : il est SUIVEUR (il a vu un terme plus grand)")
        afficher_grappe()

    etape("Dixième cotisation (Rachida) → tour complet → versement automatique par le leader")
    cotiser("r3", MEMBRES[0])
    attendre(lambda: http("GET", f"{REPLIQUES['r1']}/tontines/{TONTINE}/tours/1")[1].get("etat") == "VERSE",
             20, "versement")
    attendre(lambda: set(soldes().values()) == {10 * MONTANT}, 10, "convergence finale")
    for rid, url in REPLIQUES.items():
        t = http("GET", f"{url}/tontines/{TONTINE}/tours/1")[1]
        print(f"  {rid}: tour 1 {G}{t.get('etat')}{X} (étape {t.get('etape_saga')}) "
              f"bénéficiaire={t.get('beneficiaire')} solde={t.get('solde')} F versé={t.get('montant_verse')} F")
    print(f"  portefeuille de Rachida : {http('GET', f'{PRESTATAIRE}/portefeuilles/rachida')[1]['solde']} F")
    print(f"  caisse de la tontine    : {http('GET', f'{PRESTATAIRE}/caisses/{TONTINE}')[1]['solde']} F")
    journal = http("GET", f"{PRESTATAIRE}/journal")[1]
    depots = [e for e in journal if e["op"] == "depot"]
    virements = [e for e in journal if e["op"] == "virement"]
    print(f"  espèces déposées (T2)   : {sum(e['montant'] for e in depots)} F en {len(depots)} dépôt")
    print(f"  virements effectués     : {len(virements)} (un seul, même si la vérification est répétée)")
    print(f"  tour courant            : {http('GET', f'{NGINX}/tontines/{TONTINE}')[1].get('tour_courant')}")
    print(f"\n{G}{B}Démonstration terminée.{X}")


if __name__ == "__main__":
    main()
