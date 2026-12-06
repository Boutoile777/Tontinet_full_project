#!/usr/bin/env python3
"""Démonstration du jalon J4 — « démonstration avec panne simulée ».

Une semaine de la tontine « Femmes de Zogbo », jouée avec la VRAIE application :
Koffi encaisse dans l'appli Flutter (en ligne, puis sans réseau), Yao encaisse sur
d'autres répliques, le leader tombe pendant la collecte, le réseau revient, la
réplique arrêtée rattrape, le tour se complète et la cagnotte est versée une fois.
Pendant ce temps, Awa (membre) reçoit ses notifications MQTT et l'organisatrice
suit tout sur le tableau de bord.

Le script joue la grappe (pannes avec `docker compose`), Yao, et vérifie chaque
étape côté serveur. Il dit au présentateur quoi faire dans l'application et
attend que la saisie arrive au serveur.

    cd code && docker compose up -d --build
    .venv/bin/python scripts/demo_j4.py            # soutenance : avec l'application
    .venv/bin/python scripts/demo_j4.py --auto     # sans l'application (le script joue Koffi)

Les données sont RÉINITIALISÉES au départ (`docker compose down -v`). Avant de
lancer, déconnectez l'application d'une éventuelle ancienne session.
`paho-mqtt` (dans .venv) sert à afficher les notifications d'Awa ; sans lui, la
démonstration tourne quand même, sans ces lignes.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request
import uuid

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from demo_j2 import (  # noqa: E402  (mêmes outils que la démonstration J2)
    B, CLE_ORGANISATRICE, DOSSIER, G, J, NGINX, PRESTATAIRE, R, REPLIQUES, TLS, X,
    afficher_grappe, attendre, compose, etats, leader,
)

TONTINE = "femmes-zogbo"
MONTANT = 2000
MEMBRES = ["rachida", "awa", "fatou", "aicha", "mariam", "nafi", "adjoa", "kossiwa", "bintou", "edwige"]
KOFFI, YAO = "koffi@gmail.com", "yao@gmail.com"
# Comptes de démonstration (laboratoire). Koffi se connecte avec ceux-ci dans l'appli.
MDP_KOFFI, MDP_YAO = "Koffi-Zogbo-2026", "Yao-Zogbo-2026"
TEL_AWA, NPI_AWA, MDP_AWA = "+2290197000001", "2026000001", "Awa-Zogbo-2026"
MDP_ORGANISATRICE = os.environ.get("MOT_DE_PASSE_ORGANISATRICE", "Organisatrice-2026")

AUTO = False
NOTIFS: list[str] = []


# ------------------------------------------------------------ outils
def requete(methode: str, url: str, corps: dict | None = None, jeton: str | None = None,
            delai: float = 8) -> tuple[int, dict]:
    entetes = {"Content-Type": "application/json"}
    if jeton:
        entetes["Authorization"] = f"Bearer {jeton}"
    else:
        entetes["X-Cle-Organisatrice"] = CLE_ORGANISATRICE
    donnees = json.dumps(corps).encode() if corps is not None else None
    req = urllib.request.Request(url, data=donnees, method=methode, headers=entetes)
    try:
        with urllib.request.urlopen(req, timeout=delai, context=TLS) as r:
            return r.status, json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")
    except (urllib.error.URLError, ConnectionError, TimeoutError, OSError) as e:
        return 0, {"erreur": str(e)}


def francs(n: int | None) -> str:
    return "—" if n is None else f"{n:,}".replace(",", " ") + " F"


def nom(m: str) -> str:
    return m.capitalize()


def etape(titre: str):
    print(f"\n{B}=== {titre} ==={X}")


def faire(consigne: str):
    """Ce que le présentateur fait dans l'application (rien en mode --auto)."""
    if not AUTO:
        print(f"  {J}▶ Dans l'application : {consigne}{X}")


def pause(texte: str = "Entrée pour continuer"):
    if not AUTO:
        input(f"  {J}[{texte}]{X} ")


def vivantes() -> list[str]:
    return [rid for rid, e in etats().items() if "role" in e]


def tour(rid: str, n: int = 1) -> dict:
    return requete("GET", f"{REPLIQUES[rid]}/tontines/{TONTINE}/tours/{n}", delai=2)[1]


def soldes(n: int = 1) -> dict[str, int | None]:
    res = {}
    for rid, url in REPLIQUES.items():
        code, corps = requete("GET", f"{url}/tontines/{TONTINE}/tours/{n}/solde", delai=2)
        res[rid] = corps.get("solde") if code == 200 else None
    return res


def afficher_soldes(n: int = 1):
    s = soldes(n)
    valeurs = {v for v in s.values() if v is not None}
    couleur = G if len(valeurs) == 1 else J
    print(f"  solde du tour {n} : " + "   ".join(
        f"{rid}={couleur}{francs(v)}{X}" if v is not None else f"{rid}={R}arrêtée{X}" for rid, v in s.items()))


def converger(attendu: int, delai: float = 30) -> bool:
    """Toutes les répliques EN MARCHE voient le même solde du tour 1."""
    ok = attendre(lambda: {v for v in soldes().values() if v is not None} == {attendu}, delai,
                  f"convergence à {francs(attendu)}")
    afficher_soldes()
    return ok


def payes() -> set[str]:
    for rid in REPLIQUES:
        t = tour(rid)
        if "payes" in t:
            return set(t["payes"])
    return set()


def attendre_saisies(membres: list[str]):
    """Mode soutenance : attendre que les saisies faites dans l'appli arrivent au serveur."""
    if AUTO:
        return
    print(f"  (j'attends au serveur : {', '.join(nom(m) for m in membres)})")
    debut, dernier = time.time(), set()
    while not set(membres) <= (vus := payes()):
        nouveaux = (vus & set(membres)) - dernier
        for m in sorted(nouveaux):
            print(f"  ✓ cotisation de {nom(m)} reçue par le serveur")
        dernier |= nouveaux
        if time.time() - debut > 900:
            print(f"  {R}toujours rien après 15 min : on continue{X}")
            return
        time.sleep(0.5)
    for m in sorted(set(membres) - dernier):
        print(f"  ✓ cotisation de {nom(m)} reçue par le serveur")


def cotiser(collecteur: str, jeton: str, rid_ou_url: str, membre: str, ident: str | None = None,
            heure: str | None = None) -> str:
    """Ce que fait un téléphone : PUT /cotisations/{id}, l'id créé à la saisie (RG3)."""
    ident = ident or str(uuid.uuid4())
    url = REPLIQUES.get(rid_ou_url, rid_ou_url)
    code, corps = requete("PUT", f"{url}/cotisations/{ident}", {
        "tontine": TONTINE, "tour": 1, "membre": membre, "montant": MONTANT, "collecteur": collecteur,
        "cree_le": heure or time.strftime("%Y-%m-%dT%H:%M:%S")}, jeton=jeton)
    if code != 200:
        statut = f"{R}{code} {corps.get('detail') or corps.get('erreur')}{X}"
    else:
        statut = f"{J}doublon : non recompté{X}" if corps["doublon"] else "nouvelle"
    qui = "Koffi" if collecteur == KOFFI else "Yao"
    print(f"  {qui:5} {nom(membre):8} {francs(MONTANT)}  id {ident[:8]}… → {corps.get('replique', rid_ou_url)}"
          f"  [{statut}]  solde vu : {francs(corps.get('solde_tour'))}")
    return ident


def compte(email: str, nom_complet: str, membres: list[str], provisoire: str, definitif: str) -> str:
    """Compte du collecteur (créé par l'organisatrice), puis premier changement de mot de passe."""
    requete("PUT", f"{NGINX}/collecteurs/{email}", {"nom": nom_complet, "tontines": [TONTINE],
                                                    "mot_de_passe": provisoire})
    _, j = requete("POST", f"{NGINX}/connexion", {"email": email, "mot_de_passe": provisoire})
    _, j = requete("POST", f"{NGINX}/compte/mot-de-passe", {"ancien": provisoire, "nouveau": definitif},
                   jeton=j["acces"])
    return j["acces"]


# ------------------------------------------------------------ notifications d'Awa (MQTT)
def ecouter_awa():
    """S'abonne avec le compte MQTT d'Awa : exactement ce que reçoit son téléphone
    (le courtier refuse tout autre sujet). Affiche chaque notification une fois."""
    try:
        import paho.mqtt.client as mqtt
    except ImportError:
        print(f"  {J}paho-mqtt absent : notifications non affichées (lancez avec .venv/bin/python){X}")
        return
    code, j = requete("POST", f"{NGINX}/membres/activation",
                      {"telephone": TEL_AWA, "npi": NPI_AWA, "mot_de_passe": MDP_AWA})
    if code != 200:
        print(f"  {R}activation d'Awa : {code} {j}{X}")
        return
    _, moi = requete("GET", f"{NGINX}/membre/moi", jeton=j["acces"])
    acces = moi["mqtt"]
    vus: set[str] = set()

    def message(_c, _u, m):
        try:
            e = json.loads(m.payload)
        except ValueError:
            return
        if e.get("id_evenement") in vus:
            return  # republié par un nouveau leader : même identifiant, affiché une fois
        vus.add(e.get("id_evenement"))
        t = e.get("type")
        if t == "cotisation_enregistree":
            texte = f"Cotisation enregistrée : {francs(e['montant'])} pour le tour {e['tour']}"
        elif t == "votre_tour":
            if e.get("beneficiaire") != "awa":
                return
            texte = f"C'est votre tour ! Tour {e['tour']}, cagnotte de {francs(e['montant'])}"
        elif t == "beneficiaire_designe":
            texte = f"Tour {e['tour']} : {nom(e['beneficiaire'])} a reçu la cagnotte ({francs(e['montant'])})"
        elif t == "fiche_modifiee":
            texte = f"Votre fiche a été modifiée ({', '.join(e.get('champs', []))})"
        else:
            texte = t or "?"
        NOTIFS.append(texte)
        print(f"  {B}📱 Awa reçoit :{X} {texte}", flush=True)

    c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id=f"{acces['utilisateur']}-demo")
    c.username_pw_set(acces["utilisateur"], acces["mot_de_passe"])
    c.tls_set(ca_certs=os.path.join(DOSSIER, "tls", "ca.crt"))
    c.on_connect = lambda cl, *_: [cl.subscribe(s, qos=1) for s in acces["sujets"]]
    c.on_message = message
    c.connect("localhost", 8883)
    threading.Thread(target=c.loop_forever, daemon=True).start()
    print(f"  Awa a activé son compte ; abonnée à : {', '.join(acces['sujets'])}")


# ------------------------------------------------------------ scénario
def preparer() -> tuple[str, str]:
    print("Réinitialisation des données (docker compose down -v / up -d)…")
    compose("down", "-v")
    compose("up", "-d")
    if not attendre(lambda: all(requete("GET", f"{u}/sante", delai=1)[0] == 200 for u in REPLIQUES.values())
                    and requete("GET", f"{NGINX}/sante", delai=1)[0] == 200, 90, "grappe prête"):
        sys.exit(1)
    attendre(lambda: leader() is not None, 20, "élection")
    requete("PUT", f"{NGINX}/tontines/{TONTINE}", {"nom": "Femmes de Zogbo", "montant": MONTANT,
                                                    "nb_membres": len(MEMBRES), "frequence": "HEBDOMADAIRE"})
    koffi = compte(KOFFI, "Koffi Agbo", MEMBRES[:5], "koffi-provisoire", MDP_KOFFI)
    yao = compte(YAO, "Yao Mensah", MEMBRES[5:], "yao-provisoire", MDP_YAO)
    for i, m in enumerate(MEMBRES):
        requete("PUT", f"{REPLIQUES['r1' if i % 2 == 0 else 'r2']}/tontines/{TONTINE}/membres/{m}",
                {"nom": nom(m), "telephone": f"+2290197{i:06d}", "npi": f"20260{i:05d}",
                 "collecteur": KOFFI if i < 5 else YAO})
    code, corps = requete("PUT", f"{NGINX}/tontines/{TONTINE}/lancement", {"ordre": MEMBRES})
    if code != 200:
        print(f"{R}lancement : {code} {corps}{X}")
        sys.exit(1)
    print(f"  tontine lancée : 10 membres × {francs(MONTANT)}, ordre {', '.join(nom(m) for m in MEMBRES)}")
    print(f"  Koffi encaisse {', '.join(nom(m) for m in MEMBRES[:5])} ; Yao les cinq autres")
    return koffi, yao


def main():
    global AUTO
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--auto", action="store_true", help="sans l'application : le script joue aussi Koffi")
    AUTO = p.parse_args().auto

    koffi, yao = preparer()
    ecouter_awa()
    file_koffi: list[tuple[str, str, str]] = []  # (--auto) file d'attente du téléphone de Koffi

    etape("1. La grappe, le tableau de bord et l'application")
    afficher_grappe()
    if not AUTO:
        print(f"  Tableau de bord : {B}{NGINX}/tableau/{X}   mot de passe {B}{MDP_ORGANISATRICE}{X}")
        print(f"  Application     : collecteur {B}{KOFFI}{X}   mot de passe {B}{MDP_KOFFI}{X}")
    faire("connectez-vous en tant que Koffi ; la tontine « Femmes de Zogbo » apparaît, tour 1")
    pause("Entrée quand l'application et le tableau de bord sont ouverts")

    etape("2. En ligne : Koffi encaisse Rachida et Awa")
    faire("saisissez les cotisations de Rachida puis d'Awa (2 000 F, tour 1)")
    if AUTO:
        for m in ("rachida", "awa"):
            cotiser(KOFFI, koffi, NGINX, m)
    attendre_saisies(["rachida", "awa"])
    converger(2 * MONTANT)
    time.sleep(1)

    etape("3. Au même moment, Yao encaisse au marché, sur d'AUTRES répliques ; une réponse se perd")
    ident = cotiser(YAO, yao, "r2", "nafi")
    cotiser(YAO, yao, "r3", "adjoa")
    print("  … la réponse pour Nafi n'est pas arrivée : le téléphone de Yao renvoie le même id, à r3")
    cotiser(YAO, yao, "r3", "nafi", ident=ident)
    converger(4 * MONTANT)

    etape("4. MODE AVION : Koffi n'a plus de réseau (Nginx, le point d'entrée, est arrêté)")
    compose("stop", "nginx")
    print(f"  {R}Nginx arrêté{X} : le téléphone de Koffi ne joint plus le service")
    faire("saisissez Fatou, Aicha et Mariam : l'application les garde (« 3 en attente »)")
    if AUTO:
        for m in ("fatou", "aicha", "mariam"):
            file_koffi.append((str(uuid.uuid4()), m, time.strftime("%Y-%m-%dT%H:%M:%S")))
            print(f"  Koffi {nom(m):8} {francs(MONTANT)}  gardée sur le téléphone (en attente)")
    pause("Entrée quand les 3 cotisations sont « en attente » dans l'application")
    afficher_soldes()
    print("  → le serveur ne les a pas encore : rien n'est perdu, elles sont sur le téléphone")

    etape("5. PANNE : le leader Raft s'arrête pendant la collecte")
    ancien = leader()
    compose("stop", ancien)
    print(f"  {R}{ancien} (leader) arrêté{X}… élection d'un nouveau leader")
    attendre(lambda: leader() not in (None, ancien), 20, "nouvelle élection")
    afficher_grappe()
    survivante = vivantes()[0]
    print(f"  La collecte continue : Yao encaisse Kossiwa sur {survivante}")
    cotiser(YAO, yao, survivante, "kossiwa")
    converger(5 * MONTANT)

    etape("6. Le réseau revient : la file d'attente de Koffi part toute seule")
    compose("start", "nginx")
    attendre(lambda: requete("GET", f"{NGINX}/sante", delai=1)[0] == 200, 30, "retour de Nginx")
    print(f"  {G}Nginx relancé{X} : Nginx envoie vers les répliques en marche ({', '.join(vivantes())})")
    faire("ne touchez à rien : l'envoi repart seul (ou « Envoyer maintenant » si le compte à rebours est long)")
    if AUTO:
        for i, m, heure in file_koffi:
            cotiser(KOFFI, koffi, NGINX, m, ident=i, heure=heure)
        print("  … la réponse pour Mariam s'est perdue : l'application renvoie la même cotisation")
        i, m, heure = file_koffi[-1]
        cotiser(KOFFI, koffi, NGINX, m, ident=i, heure=heure)
    attendre_saisies(["fatou", "aicha", "mariam"])
    converger(8 * MONTANT)
    print(f"  → {ancien} est toujours arrêtée : deux répliques sur trois suffisent")

    etape(f"7. Relance de {ancien} : elle rattrape seule et redevient suiveuse")
    compose("start", ancien)
    attendre(lambda: soldes().get(ancien) == 8 * MONTANT, 60, f"rattrapage de {ancien}")
    attendre(lambda: len({e.get("leader") for e in etats().values()}) == 1
             and all(e.get("leader") for e in etats().values()), 30, "même leader partout")
    afficher_soldes()
    afficher_grappe()

    etape("8. Fin du tour : Yao encaisse Bintou et Edwige → tour complet → versement automatique")
    cotiser(YAO, yao, "r1", "bintou")
    cotiser(YAO, yao, "r2", "edwige")
    attendre(lambda: all(tour(r).get("etat") == "VERSE" for r in REPLIQUES), 30, "versement")
    converger(10 * MONTANT)
    for rid in REPLIQUES:
        t = tour(rid)
        print(f"  {rid}: tour 1 {G}{t.get('etat')}{X} (étape {t.get('etape_saga')}) bénéficiaire "
              f"{nom(t.get('beneficiaire', '?'))}, versé {francs(t.get('montant_verse'))}")
    time.sleep(2)  # laisser arriver les notifications

    etape("Bilan")
    _, cotisations = requete("GET", f"{NGINX}/tontines/{TONTINE}/cotisations")
    t1 = [c for c in cotisations if c["tour"] == 1]
    journal = requete("GET", f"{PRESTATAIRE}/journal")[1]
    virements = [e for e in journal if e.get("op") == "virement"]
    _, t = requete("GET", f"{NGINX}/tontines/{TONTINE}")
    lignes = [
        ("cotisations du tour 1", f"{len(t1)} pour {len({c['membre'] for c in t1})} membres", len(t1) == 10),
        ("doublons", "aucun : les 2 renvois ont été reconnus" if AUTO else "aucun (chaque id compté une fois)",
         len({c['id'] for c in t1}) == len(t1)),
        ("soldes des 3 répliques", " / ".join(francs(v) for v in soldes().values()),
         set(soldes().values()) == {10 * MONTANT}),
        ("virements au bénéficiaire", f"{len(virements)} (un seul, malgré la panne du leader)", len(virements) == 1),
        ("tour courant", f"{t.get('tour_courant')} (bénéficiaire : Awa)", t.get("tour_courant") == 2),
        ("notifications reçues par Awa", str(len(NOTIFS)), len(NOTIFS) >= 3 or not NOTIFS),
    ]
    for libelle, valeur, ok in lignes:
        print(f"  {G + '✓' if ok else R + '✗'}{X} {libelle:30} {valeur}")
    if not AUTO:
        print(f"\n  Portail membre d'Awa dans l'application : téléphone {B}{TEL_AWA}{X}, "
              f"mot de passe {B}{MDP_AWA}{X}")
    print(f"\n{G}{B}Démonstration terminée.{X}" if all(ok for *_, ok in lignes)
          else f"\n{R}{B}Démonstration terminée avec des écarts (voir ✗).{X}")


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print(f"\n{J}Interrompue. Pour remettre la grappe d'aplomb : docker compose up -d{X}")
