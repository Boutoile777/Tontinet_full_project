#!/usr/bin/env python3
"""Outil de l'organisatrice de TontiNet (ligne de commande).

L'organisatrice crée les tontines et les comptes des collecteurs, lance les
tontines, tranche les conflits de fiches et suit la collecte. Toutes les
requêtes passent en HTTPS par Nginx, avec sa clé (`X-Cle-Organisatrice`).

    python3 scripts/organisatrice.py tableau femmes-zogbo --suivre   tableau de bord, mis à jour en direct
    python3 scripts/organisatrice.py tableau                          toutes les tontines
    python3 scripts/organisatrice.py tontines
    python3 scripts/organisatrice.py creer-tontine quartier-ahouansori --nom "Quartier Ahouansori" --montant 1000 --membres 12
    python3 scripts/organisatrice.py collecteurs
    python3 scripts/organisatrice.py creer-collecteur yao@example.com --nom "Yao Mensah" --tontines femmes-zogbo --mot-de-passe provisoire-1
    python3 scripts/organisatrice.py reinitialiser yao@example.com --mot-de-passe provisoire-2
    python3 scripts/organisatrice.py lancer quartier-ahouansori [--ordre m1,m2,…]   (sans ordre : tirage au sort)
    python3 scripts/organisatrice.py conflits femmes-zogbo
    python3 scripts/organisatrice.py trancher femmes-zogbo awa --garder 1 --telephone +22901962222
    python3 scripts/organisatrice.py signalements femmes-zogbo

Variables : TONTINET_SERVEUR (https://localhost:8443), CLE_ORGANISATRICE.
Bibliothèque standard seulement.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import ssl
import sys
import time
import urllib.error
import urllib.request

DOSSIER = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SERVEUR = os.environ.get("TONTINET_SERVEUR", "https://localhost:8443")
REPLIQUES = {"r1": "https://localhost:8001", "r2": "https://localhost:8002", "r3": "https://localhost:8003"}
CLE = os.environ.get("CLE_ORGANISATRICE", "organisatrice-labo")
TLS = ssl.create_default_context(cafile=os.path.join(DOSSIER, "tls", "ca.crt"))

COULEURS = sys.stdout.isatty() and os.environ.get("NO_COLOR") is None
def _c(code: str) -> str:
    return code if COULEURS else ""
VERT, ORANGE, ROUGE, BLEU, GRIS, GRAS, FIN = (_c(x) for x in (
    "\033[32m", "\033[33m", "\033[31m", "\033[34m", "\033[90m", "\033[1m", "\033[0m"))


class ErreurService(Exception):
    pass


# ------------------------------------------------------------ accès au service
def http(methode: str, chemin: str, corps: dict | None = None, base: str = SERVEUR, delai: float = 6):
    donnees = json.dumps(corps).encode() if corps is not None else None
    req = urllib.request.Request(base + chemin, data=donnees, method=methode,
                                 headers={"Content-Type": "application/json", "X-Cle-Organisatrice": CLE})
    try:
        with urllib.request.urlopen(req, timeout=delai, context=TLS) as r:
            return json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        try:
            detail = json.loads(e.read() or b"{}").get("detail", "")
        except json.JSONDecodeError:
            detail = ""
        raise ErreurService(f"{e.code} {detail}".strip()) from None
    except (urllib.error.URLError, ConnectionError, TimeoutError) as e:
        raise ErreurService(f"service injoignable ({getattr(e, 'reason', e)})") from None


def lire(chemin: str, defaut=None, **kw):
    try:
        return http("GET", chemin, **kw)
    except ErreurService:
        return defaut


# ------------------------------------------------------------ dessin
BLOCS = " ▏▎▍▌▋▊▉█"
COLONNES = " ▁▂▃▄▅▆▇█"


def francs(n: int) -> str:
    return f"{n:,}".replace(",", " ") + " F"


def barre(valeur: float, maximum: float, largeur: int = 28, couleur: str = BLEU) -> str:
    """Barre horizontale avec huitièmes de bloc : « ████████▍░░░░ »."""
    if maximum <= 0:
        return GRIS + "░" * largeur + FIN
    huitiemes = round(max(0.0, min(1.0, valeur / maximum)) * largeur * 8)
    plein, reste = divmod(huitiemes, 8)
    corps = "█" * plein + (BLOCS[reste] if reste else "")
    return couleur + corps + FIN + GRIS + "░" * (largeur - len(corps)) + FIN


def colonnes(valeurs: list[int]) -> str:
    """Petit histogramme vertical sur une ligne : « ▁▃█▅ »."""
    haut = max(valeurs, default=0)
    if haut == 0:
        return GRIS + "▁" * len(valeurs) + FIN
    return BLEU + "".join(COLONNES[max(1, round(v / haut * 8))] if v else GRIS + "▁" + BLEU
                          for v in valeurs) + FIN


def titre(texte: str):
    print(f"\n{GRAS}{texte}{FIN}")


def nom_membre(m: dict) -> str:
    return f"{m.get('prenom', '')} {m.get('nom', '')}".strip() or m["membre"]


# ------------------------------------------------------------ tableau de bord
def comptees(cotisations: list[dict]) -> list[dict]:
    """Une cotisation par (tour, membre), la même que le serveur : le plus petit identifiant."""
    gardees: dict[tuple, dict] = {}
    for c in sorted(cotisations, key=lambda c: c["id"]):
        gardees.setdefault((c["tour"], c["membre"]), c)
    return list(gardees.values())


def tableau_grappe():
    titre("Grappe (3 répliques)")
    morceaux = []
    for rid, url in REPLIQUES.items():
        e = lire("/etat", base=url, delai=2)
        if e is None:
            morceaux.append(f"{rid} {ROUGE}● injoignable{FIN}")
        else:
            couleur = VERT if e.get("role") == "LEADER" else BLEU
            morceaux.append(f"{rid} {couleur}● {e.get('role', '?').lower()}{FIN} {GRIS}terme {e.get('terme')}{FIN}")
    print("  " + "    ".join(morceaux))


def tableau_tontine(tid: str):
    t = http("GET", f"/tontines/{tid}")
    cot = lire(f"/tontines/{tid}/cotisations", [])
    membres = {m["membre"]: m for m in t["membres"]}
    montant, n = t["montant"], t["nb_membres"]
    attendu = montant * n
    courant = t.get("tour_courant")

    print(f"{GRAS}{t['nom']}{FIN}  {GRIS}({tid}){FIN}   {francs(montant)} par tour · {n} membres · "
          f"{t['frequence'].lower()} · phase {GRAS}{t['phase'].lower()}{FIN}")
    if t["phase"] == "CREEE":
        titre(f"Inscriptions : {len(membres)}/{n}")
        print(f"  {barre(len(membres), n, 40)}  {len(membres)}/{n}")
        return

    # 1. Collecte par tour : solde et état du versement
    titre("Collecte par tour")
    for tour in t["tours"]:
        num = tour["numero"]
        detail = lire(f"/tontines/{tid}/tours/{num}", {}) or {}
        solde = detail.get("solde", 0)
        benef = nom_membre(membres.get(tour["beneficiaire"], {"membre": tour["beneficiaire"]}))
        etat = tour["etat"]
        if etat == "VERSE":
            fin, couleur = f"{VERT}✔ versé{FIN} à {benef}", VERT
        elif etat == "VERSEMENT_EN_COURS":
            fin, couleur = f"{ORANGE}⟳ versement en cours{FIN} → {benef}", ORANGE
        elif num == courant:
            fin, couleur = f"{BLEU}◀ en cours{FIN}, bénéficiaire {benef}", BLEU
        else:
            fin, couleur = f"{GRIS}à venir · {benef}{FIN}", GRIS
        print(f"  T{num:<3}{barre(solde, attendu, 28, couleur)} {francs(solde):>10} / {francs(attendu):<10} {fin}")

    # 2. Tour courant : qui a payé
    if courant:
        payes = {c["membre"] for c in comptees(cot) if c["tour"] == courant}
        manque = sorted(nom_membre(m) for mid, m in membres.items() if mid not in payes)
        titre(f"Tour {courant} : {len(payes)}/{n} membres ont payé")
        print(f"  {barre(len(payes), n, 40, VERT)}  {round(100 * len(payes) / n)} %")
        if manque:
            print(f"  {ORANGE}À encaisser{FIN} : {', '.join(manque)}")
    elif t["phase"] == "TERMINEE":
        titre("Tontine terminée : tous les tours sont versés")

    # 3. Encaissé par collecteur
    par_collecteur: dict[str, int] = {}
    for c in comptees(cot):
        par_collecteur[c["collecteur"] or "?"] = par_collecteur.get(c["collecteur"] or "?", 0) + c["montant"]
    if par_collecteur:
        noms = {c["id"]: c["nom"] for c in lire("/collecteurs", [])}
        haut = max(par_collecteur.values())
        titre("Encaissé par collecteur (toute la tontine)")
        for cid, total in sorted(par_collecteur.items(), key=lambda x: -x[1]):
            print(f"  {noms.get(cid, cid)[:22]:<22} {barre(total, haut, 30)} {francs(total):>10}")

    # 4. Activité des 14 derniers jours (heure de saisie sur le téléphone)
    jours = [dt.date.today() - dt.timedelta(days=i) for i in range(13, -1, -1)]
    compte = {j: 0 for j in jours}
    for c in cot:
        try:
            j = dt.date.fromisoformat((c.get("cree_le") or "")[:10])
        except ValueError:
            continue
        if j in compte:
            compte[j] += 1
    titre("Cotisations saisies par jour (14 jours)")
    print(f"  {colonnes(list(compte.values()))}  {GRIS}{jours[0]:%d/%m} → aujourd'hui · "
          f"{sum(compte.values())} saisies{FIN}")

    # 5. À traiter par l'organisatrice
    conflits = (lire(f"/tontines/{tid}/conflits", {}) or {}).get("membres", [])
    signalements = (lire(f"/tontines/{tid}/signalements", {}) or {}).get("signalements", [])
    reinit = [c for c in lire("/collecteurs", []) if c.get("demande_reinit") and tid in c.get("tontines", [])]
    titre("À traiter")
    print(f"  {ROUGE if conflits else VERT}●{FIN} {len(conflits)} fiche(s) en conflit"
          + (f" : {', '.join(f['membre'] for f in conflits)}  → trancher" if conflits else ""))
    print(f"  {ORANGE if signalements else VERT}●{FIN} {len(signalements)} signalement(s) de collecteur")
    for s in signalements[-3:]:
        print(f"      {GRIS}{s.get('cree_le', '')[:16]}{FIN} {s['collecteur']} : {s['message'][:70]}")
    print(f"  {ORANGE if reinit else VERT}●{FIN} {len(reinit)} demande(s) de mot de passe oublié"
          + (f" : {', '.join(c['id'] for c in reinit)}" if reinit else ""))


def tableau_general():
    tontines = http("GET", "/tontines")
    titre("Tontines")
    if not tontines:
        print("  aucune tontine")
    for resume in tontines:
        t = lire(f"/tontines/{resume['id']}")
        if t is None:
            continue
        courant, n = t.get("tour_courant"), t["nb_membres"]
        verses = sum(1 for x in t["tours"] if x["etat"] == "VERSE")
        if t["phase"] == "CREEE":
            info = f"{barre(len(t['membres']), n, 20, GRIS)} {len(t['membres'])}/{n} inscrits"
        else:
            info = f"{barre(verses, n, 20, VERT)} {verses}/{n} tours versés" + (
                f" · tour {courant} en cours" if courant else "")
        print(f"  {t['nom'][:24]:<24} {GRIS}{t['phase'].lower():<8}{FIN} {info}")


def cmd_tableau(a):
    def dessiner():
        if a.suivre:
            print("\033[2J\033[H", end="")
        print(f"{GRAS}TontiNet — tableau de bord de l'organisatrice{FIN}   "
              f"{GRIS}{time.strftime('%d/%m/%Y %H:%M:%S')}{FIN}\n")
        try:
            tableau_tontine(a.tontine) if a.tontine else tableau_general()
        except ErreurService as e:
            print(f"{ROUGE}{e}{FIN}")
        tableau_grappe()
        if a.suivre:
            print(f"\n{GRIS}mise à jour toutes les {a.suivre} s · Ctrl+C pour quitter{FIN}")

    if not a.suivre:
        dessiner()
        return
    try:
        while True:
            dessiner()
            time.sleep(a.suivre)
    except KeyboardInterrupt:
        print()


# ------------------------------------------------------------ commandes
def cmd_tontines(_):
    for t in http("GET", "/tontines"):
        print(f"{t['id']:<28} {t['phase']:<9} {t['nom']}")


def cmd_creer_tontine(a):
    r = http("PUT", f"/tontines/{a.id}", {"nom": a.nom, "montant": a.montant, "nb_membres": a.membres,
                                          "frequence": a.frequence})
    print(f"tontine {a.id} " + ("déjà créée (même contenu)" if r.get("doublon") else "créée"))


def cmd_collecteurs(_):
    for c in http("GET", "/collecteurs"):
        etat = f"{ORANGE}mot de passe oublié ({c['demande_reinit']}){FIN}" if c.get("demande_reinit") else (
            f"{GRIS}mot de passe provisoire{FIN}" if c.get("provisoire") else "")
        print(f"{c['id']:<32} {c['nom']:<22} {','.join(c['tontines']):<30} {etat}")


def cmd_creer_collecteur(a):
    corps = {"nom": a.nom, "tontines": [x for x in a.tontines.split(",") if x]}
    if a.mot_de_passe:
        corps["mot_de_passe"] = a.mot_de_passe
    r = http("PUT", f"/collecteurs/{a.email}", corps)
    print(f"collecteur {r['id']} : tontines {', '.join(r['tontines']) or '—'}"
          + (" ; mot de passe provisoire à changer à la connexion" if r.get("provisoire") else ""))


def cmd_reinitialiser(a):
    http("PUT", f"/collecteurs/{a.email}/mot-de-passe", {"mot_de_passe": a.mot_de_passe})
    print(f"{a.email} : nouveau mot de passe provisoire ; ses sessions sont fermées")


def cmd_lancer(a):
    corps = {"ordre": a.ordre.split(",")} if a.ordre else {}
    r = http("PUT", f"/tontines/{a.id}/lancement", corps)
    print(f"tontine {a.id} lancée ; ordre des bénéficiaires : {', '.join(r.get('ordre', []))}")


def cmd_conflits(a):
    fiches = http("GET", f"/tontines/{a.tontine}/conflits")["membres"]
    if not fiches:
        print("aucune fiche en conflit")
    for f in fiches:
        print(f"{GRAS}{f['membre']}{FIN}  contexte {f['contexte']}")
        for i, v in enumerate(f["versions"], 1):
            print(f"  [{i}] {v.get('prenom', '')} {v['nom']} · âge {v.get('age') or '—'} · tél. {v['telephone']} "
                  f"· écrit par {v['auteur']} {GRIS}{v['version']}{FIN}")
    if fiches:
        print(f"\n{GRIS}trancher : organisatrice.py trancher {a.tontine} MEMBRE --garder N "
              f"[--telephone NUMÉRO si les numéros diffèrent]{FIN}")


def cmd_trancher(a):
    f = http("GET", f"/tontines/{a.tontine}/membres/{a.membre}")
    v = f["versions"][a.garder - 1]
    corps = {"nom": a.nom or v["nom"], "prenom": a.prenom if a.prenom is not None else v.get("prenom", ""),
             "age": v.get("age", 0), "quartier": v.get("quartier", ""), "profession": v.get("profession", ""),
             "collecteur": v.get("collecteur", ""), "auteur": "organisatrice", "contexte": f["contexte"]}
    if a.telephone:
        corps["telephone"] = a.telephone
    if a.npi:
        corps["npi"] = a.npi
    r = http("PUT", f"/tontines/{a.tontine}/membres/{a.membre}", corps)
    print(f"{a.membre} : {r['statut']} ; en conflit : {r['en_conflit']}")


def cmd_signalements(a):
    for s in http("GET", f"/tontines/{a.tontine}/signalements")["signalements"]:
        print(f"{s.get('cree_le', '')[:16]}  {s['collecteur']:<28} {s.get('membre') or '—':<10} {s['message']}")


def main():
    p = argparse.ArgumentParser(description="Outil de l'organisatrice de TontiNet")
    sp = p.add_subparsers(dest="commande", required=True)

    s = sp.add_parser("tableau", help="tableau de bord (graphiques)")
    s.add_argument("tontine", nargs="?")
    s.add_argument("--suivre", type=float, nargs="?", const=2.0, default=0,
                   help="mettre à jour toutes les N secondes (2 par défaut)")
    s.set_defaults(f=cmd_tableau)

    sp.add_parser("tontines").set_defaults(f=cmd_tontines)
    s = sp.add_parser("creer-tontine")
    s.add_argument("id")
    s.add_argument("--nom", required=True)
    s.add_argument("--montant", type=int, required=True)
    s.add_argument("--membres", type=int, required=True)
    s.add_argument("--frequence", default="HEBDOMADAIRE", choices=["QUOTIDIENNE", "HEBDOMADAIRE", "QUINZAINE", "MENSUELLE", "BIMESTRIELLE",
                            "TRIMESTRIELLE", "SEMESTRIELLE", "ANNUELLE"])
    s.set_defaults(f=cmd_creer_tontine)

    sp.add_parser("collecteurs").set_defaults(f=cmd_collecteurs)
    s = sp.add_parser("creer-collecteur", help="créer un compte, ou changer ses tontines")
    s.add_argument("email")
    s.add_argument("--nom", required=True)
    s.add_argument("--tontines", default="", help="identifiants séparés par des virgules")
    s.add_argument("--mot-de-passe", help="provisoire (8 caractères au moins)")
    s.set_defaults(f=cmd_creer_collecteur)
    s = sp.add_parser("reinitialiser", help="répondre à « mot de passe oublié »")
    s.add_argument("email")
    s.add_argument("--mot-de-passe", required=True)
    s.set_defaults(f=cmd_reinitialiser)

    s = sp.add_parser("lancer")
    s.add_argument("id")
    s.add_argument("--ordre", help="membres séparés par des virgules ; absent = tirage au sort")
    s.set_defaults(f=cmd_lancer)

    s = sp.add_parser("conflits")
    s.add_argument("tontine")
    s.set_defaults(f=cmd_conflits)
    s = sp.add_parser("trancher", help="régler une fiche en conflit")
    s.add_argument("tontine")
    s.add_argument("membre")
    s.add_argument("--garder", type=int, default=1, help="numéro de la version gardée (voir « conflits »)")
    s.add_argument("--nom")
    s.add_argument("--prenom")
    s.add_argument("--telephone", help="obligatoire si les versions ont des numéros différents")
    s.add_argument("--npi")
    s.set_defaults(f=cmd_trancher)

    s = sp.add_parser("signalements")
    s.add_argument("tontine")
    s.set_defaults(f=cmd_signalements)

    a = p.parse_args()
    try:
        a.f(a)
    except ErreurService as e:
        sys.exit(f"{ROUGE}erreur : {e}{FIN}")


if __name__ == "__main__":
    main()
