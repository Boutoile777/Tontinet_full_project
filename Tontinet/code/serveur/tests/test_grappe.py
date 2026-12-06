"""Tests d'intégration : trois vraies répliques (gRPC sur localhost) dans le même processus.

On y vérifie ce que la démonstration J2 montre à la main :
  - un seul leader est élu ;
  - des cotisations écrites sur deux répliques différentes convergent ;
  - une réplique arrêtée puis relancée rattrape tout ;
  - la panne du leader provoque une nouvelle élection, et le service continue ;
  - un tour complet est versé une seule fois (saga avec le prestataire simulé).
"""
import asyncio
import socket
import sys
import time
from pathlib import Path

import httpx
import pytest

from tontinet.app import Config, Replique
from tontinet.notifieur import NotifieurMemoire

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "prestataire"))
import prestataire as presta  # noqa: E402


CLE = "cle-organisatrice-de-test"


def port_libre() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


MDP_ORGANISATRICE = "Organisatrice-2026"


class Grappe:
    def __init__(self, dossier: Path, n: int = 3):
        self.dossier = dossier
        self.ports = {f"r{i}": port_libre() for i in range(1, n + 1)}
        self.repliques: dict[str, Replique] = {}
        self.transport_presta = httpx.ASGITransport(app=presta.app)

    def config(self, rid: str) -> Config:
        return Config(
            id=rid,
            pairs={p: f"127.0.0.1:{port}" for p, port in self.ports.items() if p != rid},
            port_grpc=self.ports[rid],
            donnees=str(self.dossier / f"{rid}.db"),
            election_min=0.3, election_max=0.6, battement=0.05, anti_entropie=0.2, periode_saga=0.1,
            secret_jetons="secret-de-test", cle_organisatrice=CLE,
            mot_de_passe_organisatrice=MDP_ORGANISATRICE, mqtt_mot_de_passe_organisatrice="mqtt-orga",
        )

    async def demarrer(self, rid: str):
        rep = Replique(self.config(rid), notifieur=NotifieurMemoire(), transport_paiement=self.transport_presta)
        await rep.demarrer()
        self.repliques[rid] = rep

    async def arreter(self, rid: str):
        await self.repliques.pop(rid).arreter()

    def client(self, rid: str) -> httpx.AsyncClient:
        return httpx.AsyncClient(transport=httpx.ASGITransport(app=self.repliques[rid].api), base_url="http://t")

    async def requete(self, rid: str, methode: str, chemin: str, **kw) -> httpx.Response:
        """Par défaut en tant qu'organisatrice ; passer headers=… pour un collecteur."""
        kw.setdefault("headers", {"X-Cle-Organisatrice": CLE})
        async with self.client(rid) as c:
            return await c.request(methode, chemin, **kw)

    def leaders(self) -> list[str]:
        return [r for r, rep in self.repliques.items() if rep.noeud.role == "LEADER"]

    async def attendre(self, condition, delai=10.0, message="condition"):
        fin = time.monotonic() + delai
        while time.monotonic() < fin:
            if condition():
                return
            await asyncio.sleep(0.05)
        raise AssertionError(f"délai dépassé : {message}")

    async def attendre_leader(self) -> str:
        await self.attendre(lambda: len(self.leaders()) == 1, message="élection d'un leader")
        return self.leaders()[0]


@pytest.fixture(autouse=True)
def prestataire_vierge():
    for d in (presta.caisses, presta.portefeuilles, presta.operations):
        d.clear()
    presta.bloques.clear()
    presta.journal.clear()


def lancer(coro):
    return asyncio.run(asyncio.wait_for(coro, timeout=60))


async def preparer_tontine(g: Grappe, via: str, n_membres: int = 3, montant: int = 2000):
    r = await g.requete(via, "PUT", "/tontines/zogbo",
                        json={"nom": "Femmes de Zogbo", "montant": montant, "nb_membres": n_membres})
    assert r.status_code == 200, r.text
    membres = [f"m{i}" for i in range(1, n_membres + 1)]
    for i, m in enumerate(membres):
        rid = list(g.repliques)[i % len(g.repliques)]  # inscriptions réparties sur les répliques
        r = await g.requete(rid, "PUT", f"/tontines/zogbo/membres/{m}",
                            json={"nom": m.upper(), "telephone": f"0197000{i:03d}"})
        assert r.status_code == 200, r.text
    r = await g.requete(via, "PUT", "/tontines/zogbo/lancement", json={"ordre": membres})
    assert r.status_code == 200, r.text
    await g.attendre(lambda: all(rep.machine.tontines.get("zogbo", {}).get("phase") == "LANCEE"
                                 for rep in g.repliques.values()), message="lancement répliqué")
    return membres


def cotisation(membre: str, tour: int = 1, montant: int = 2000) -> dict:
    return {"tontine": "zogbo", "tour": tour, "membre": membre, "montant": montant, "collecteur": "koffi"}


async def soldes(g: Grappe, tour: int = 1) -> dict[str, int]:
    return {rid: rep.registre.solde("zogbo", tour) for rid, rep in g.repliques.items()}


# ====================================================================== tests
def test_un_seul_leader(tmp_path):
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        leader = await g.attendre_leader()
        await asyncio.sleep(1.0)  # stabilité : pas de nouvelle élection sans panne
        assert g.leaders() == [leader]
        termes = {rep.noeud.terme for rep in g.repliques.values()}
        assert len(termes) == 1
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def test_convergence_et_panne_d_une_replique(tmp_path):
    """Démonstration J2 : écritures sur deux répliques, arrêt de r3, relance, convergence."""
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        await g.attendre_leader()
        await preparer_tontine(g, via="r2", n_membres=6)  # r2 : relais vers le leader si besoin

        # Écritures sur deux répliques différentes
        r = await g.requete("r1", "PUT", "/cotisations/c1", json=cotisation("m1"))
        assert r.json()["doublon"] is False
        await g.requete("r2", "PUT", "/cotisations/c2", json=cotisation("m2"))
        await g.attendre(lambda: set(lancer_soldes(g).values()) == {4000}, message="convergence à 4000")

        # Panne de r3 : la collecte continue sur r1 et r2
        await g.arreter("r3")
        await g.requete("r1", "PUT", "/cotisations/c3", json=cotisation("m3"))
        await g.requete("r2", "PUT", "/cotisations/c4", json=cotisation("m4"))
        r = await g.requete("r2", "PUT", "/cotisations/c4", json=cotisation("m4"))  # réémission
        assert r.json()["doublon"] is True
        r = await g.requete("r1", "PUT", "/cotisations/c4", json=cotisation("m4"))  # sur une autre réplique
        await g.attendre(lambda: set(lancer_soldes(g).values()) == {8000}, message="convergence à 8000")

        # Relance de r3 : il rattrape par anti-entropie (et relit son journal Raft)
        await g.demarrer("r3")
        await g.attendre(lambda: set(lancer_soldes(g).values()) == {8000} and len(g.repliques) == 3,
                         message="r3 a rattrapé")
        await g.attendre(lambda: g.repliques["r3"].machine.tontines.get("zogbo", {}).get("phase") == "LANCEE",
                         message="r3 a rejoué le journal Raft")
        assert len(g.repliques["r3"].registre.cotisations) == 4
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def lancer_soldes(g: Grappe) -> dict[str, int]:
    return {rid: rep.registre.solde("zogbo", 1) for rid, rep in g.repliques.items()}


def test_panne_du_leader(tmp_path):
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        ancien = await g.attendre_leader()
        terme = g.repliques[ancien].noeud.terme
        await g.arreter(ancien)
        nouveau = await g.attendre_leader()
        assert nouveau != ancien and g.repliques[nouveau].noeud.terme > terme
        # Le service critique continue avec 2 serveurs sur 3 (majorité)
        suiveur = next(r for r in g.repliques if r != nouveau)
        r = await g.requete(suiveur, "PUT", "/tontines/apres-panne",
                            json={"nom": "X", "montant": 1000, "nb_membres": 2})
        assert r.status_code == 200, r.text
        # L'ancien leader revient : il redevient suiveur et rattrape le journal
        await g.demarrer(ancien)
        await g.attendre(lambda: "apres-panne" in g.repliques[ancien].machine.tontines,
                         message="ancien leader à jour")
        assert g.repliques[ancien].noeud.role == "SUIVEUR"
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def test_sans_majorite_pas_d_operation_critique(tmp_path):
    """Deux serveurs sur trois en panne : la collecte continue (AP), pas le critique (CP)."""
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        await g.attendre_leader()
        await preparer_tontine(g, via="r1", n_membres=3)
        seul = "r1"
        for rid in [r for r in list(g.repliques) if r != seul]:
            await g.arreter(rid)
        g.repliques[seul].noeud.delai_commande = 1.0
        r = await g.requete(seul, "PUT", "/cotisations/c1", json=cotisation("m1"))
        assert r.status_code == 200  # AP : la collecte continue
        r = await g.requete(seul, "PUT", "/tontines/autre", json={"nom": "Y", "montant": 1000, "nb_membres": 2})
        assert r.status_code == 503  # CP : pas de majorité, refus
        assert r.headers.get("Retry-After")
        await g.arreter(seul)

    lancer(scenario())


def test_versement_automatique_une_seule_fois(tmp_path):
    """Tour complet (espèces encaissées sur trois répliques) -> saga : dépôt, virement, versé, notification."""
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        await g.attendre_leader()
        await preparer_tontine(g, via="r1", n_membres=3)

        await g.requete("r1", "PUT", "/cotisations/c1", json=cotisation("m1"))
        await g.requete("r2", "PUT", "/cotisations/c2", json=cotisation("m2"))
        await asyncio.sleep(0.5)
        assert all(rep.machine.tour("zogbo", 1)["etat"] == "OUVERT" for rep in g.repliques.values())
        await g.requete("r3", "PUT", "/cotisations/c3", json=cotisation("m3"))  # la dernière

        await g.attendre(lambda: all(rep.machine.tour("zogbo", 1)["etat"] == "VERSE"
                                     for rep in g.repliques.values()), message="tour 1 versé partout")
        assert presta.portefeuilles["m1"] == 6000
        assert presta.caisses["zogbo"] == 0
        assert sum(1 for e in presta.journal if e["op"] == "depot") == 1
        assert sum(1 for e in presta.journal if e["op"] == "virement") == 1
        leader = g.leaders()[0]
        sujets = [s for s, _ in g.repliques[leader].notifieur.publies]
        assert "tontinet/zogbo/tours/1/beneficiaire" in sujets
        # Le tour 2 est ouvert ; une cotisation tardive sur le tour 1 est refusée
        r = await g.requete("r1", "PUT", "/cotisations/c9", json=cotisation("m1", tour=1))
        assert r.status_code == 409
        r = await g.requete("r1", "GET", "/tontines/zogbo")
        assert r.json()["tour_courant"] == 2
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def test_compensation_si_virement_refuse(tmp_path):
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        await g.attendre_leader()
        await preparer_tontine(g, via="r1", n_membres=2)
        presta.bloques.add("m1")  # portefeuille du bénéficiaire bloqué
        await g.requete("r1", "PUT", "/cotisations/c1", json=cotisation("m1"))
        await g.requete("r1", "PUT", "/cotisations/c2", json=cotisation("m2"))
        leader = g.leaders()[0]
        await g.attendre(lambda: g.repliques[leader].machine.tour("zogbo", 1)["echecs"] >= 1,
                         message="compensation C1")
        assert g.repliques[leader].machine.tour("zogbo", 1)["etat"] in ("OUVERT", "VERSEMENT_EN_COURS")
        presta.bloques.discard("m1")  # le problème est réglé : le versement est retenté
        await g.attendre(lambda: g.repliques[leader].machine.tour("zogbo", 1)["etat"] == "VERSE",
                         delai=15, message="versement retenté")
        depots = [e for e in presta.journal if e["op"] == "depot"]
        assert len(depots) == 1  # même clé : pas de second dépôt
        assert presta.portefeuilles["m1"] == 4000
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


# ---------------------------------------------------------------------- partition simulée
def isoler(rep):
    """Coupe une réplique du réseau Raft dans les deux sens (partition simulée)."""
    noeud = rep.noeud
    rep._originaux = (noeud._appel, noeud.recevoir_vote, noeud.recevoir_ajout)

    async def injoignable(*a, **k):
        return None

    async def refuse(*a, **k):
        raise ConnectionError("réplique isolée")

    noeud._appel = injoignable
    noeud.recevoir_vote = refuse
    noeud.recevoir_ajout = refuse


def reconnecter(rep):
    rep.noeud._appel, rep.noeud.recevoir_vote, rep.noeud.recevoir_ajout = rep._originaux
    for attr in ("_appel", "recevoir_vote", "recevoir_ajout"):
        del rep.noeud.__dict__[attr]  # retour aux méthodes de la classe


def test_suiveur_isole_ne_perturbe_pas_le_groupe(tmp_path):
    """Pré-vote : un serveur isolé ne fait pas monter son terme et ne détrône pas le leader à son retour."""
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        leader = await g.attendre_leader()
        terme = g.repliques[leader].noeud.terme
        isole = next(r for r in g.repliques if r != leader)

        isoler(g.repliques[isole])
        await asyncio.sleep(3.0)  # ~5 à 10 délais d'élection
        assert g.repliques[isole].noeud.terme == terme, "le serveur isolé a fait monter son terme"
        assert g.leaders() == [leader]

        reconnecter(g.repliques[isole])
        await asyncio.sleep(1.5)
        assert g.leaders() == [leader], "le retour du serveur isolé a provoqué un changement de leader"
        assert all(rep.noeud.terme == terme for rep in g.repliques.values())
        assert g.repliques[isole].noeud.leader == leader
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def test_leader_isole_est_remplace(tmp_path):
    """Le pré-vote n'empêche pas l'élection quand le leader est réellement coupé de la majorité."""
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        ancien = await g.attendre_leader()
        isoler(g.repliques[ancien])
        await g.attendre(lambda: any(r != ancien and rep.noeud.role == "LEADER" for r, rep in g.repliques.items()),
                         message="nouveau leader côté majoritaire")
        nouveau = next(r for r, rep in g.repliques.items() if r != ancien and rep.noeud.role == "LEADER")
        # Côté minoritaire, l'ancien leader ne peut rien valider (CP)
        g.repliques[ancien].noeud.delai_commande = 0.5
        r = await g.requete(ancien, "PUT", "/tontines/x", json={"nom": "X", "montant": 1000, "nb_membres": 2})
        assert r.status_code == 503
        reconnecter(g.repliques[ancien])
        await g.attendre(lambda: g.repliques[ancien].noeud.role == "SUIVEUR"
                         and g.repliques[ancien].noeud.leader == nouveau, message="ancien leader rentré dans le rang")
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def test_fiche_modifiee_en_parallele_sur_deux_repliques(tmp_path):
    """Cas du cours (leçon 3.1.3) de bout en bout : API REST, anti-entropie gRPC, règlement."""
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        await g.attendre_leader()
        await preparer_tontine(g, via="r1", n_membres=3)
        lu = (await g.requete("r1", "GET", "/tontines/zogbo/membres/m1")).json()
        assert not lu["en_conflit"] and len(lu["versions"]) == 1

        # Koffi (sur r1) et Yao (sur r2) modifient le numéro à partir de la même lecture.
        for rid, auteur, tel in (("r1", "koffi", "0197111111"), ("r2", "yao", "0196222222")):
            r = await g.requete(rid, "PUT", "/tontines/zogbo/membres/m1",
                                json={"nom": "M1", "telephone": tel, "auteur": auteur, "contexte": lu["contexte"]})
            assert r.status_code == 200 and r.json()["statut"] == "nouvelle", r.text

        def conflit_partout():
            return all(rep.registre.adhesions.en_conflit("zogbo/m1") for rep in g.repliques.values())
        await g.attendre(conflit_partout, message="conflit détecté sur les trois répliques")
        conflits = (await g.requete("r3", "GET", "/tontines/zogbo/conflits")).json()
        assert [f["membre"] for f in conflits["membres"]] == ["m1"]
        fiche = conflits["membres"][0]
        assert len(fiche["versions"]) == 2
        assert all(v["telephone"].startswith("******") for v in fiche["versions"])  # RG7

        # L'organisatrice règle le conflit depuis r3.
        r = await g.requete("r3", "PUT", "/tontines/zogbo/membres/m1",
                            json={"nom": "M1", "telephone": "0196222222", "auteur": "orga",
                                  "contexte": fiche["contexte"]})
        assert r.status_code == 200 and not r.json()["en_conflit"], r.text
        await g.attendre(lambda: not any(rep.registre.adhesions.en_conflit("zogbo/m1")
                                         for rep in g.repliques.values()), message="règlement répliqué")
        etats = {rep.registre.adhesions.etat() for rep in g.repliques.values()}
        assert len(etats) == 1
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def test_lancement_par_tirage_reemis_sur_une_autre_replique(tmp_path):
    """Le client n'a pas reçu la réponse du lancement (tirage au sort) et le renvoie
    ailleurs : 200 + doublon, avec l'ordre tiré la première fois, pas un 409."""
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        await g.attendre_leader()
        r = await g.requete("r1", "PUT", "/tontines/zogbo", json={"nom": "Z", "montant": 1000, "nb_membres": 4})
        assert r.status_code == 200, r.text
        for m in ("awa", "fatou", "nafi", "edwige"):
            r = await g.requete("r1", "PUT", f"/tontines/zogbo/membres/{m}", json={"nom": m, "telephone": "01970000"})
            assert r.status_code == 200, r.text
        premier = await g.requete("r1", "PUT", "/tontines/zogbo/lancement", json={})
        assert premier.status_code == 200 and not premier.json()["doublon"], premier.text
        for rid in ("r1", "r2", "r3"):
            r = await g.requete(rid, "PUT", "/tontines/zogbo/lancement", json={})
            assert r.status_code == 200, r.text
            assert r.json()["doublon"] and r.json()["ordre"] == premier.json()["ordre"]
        await g.attendre(lambda: {tuple(rep.machine.tontines["zogbo"]["ordre"]) for rep in g.repliques.values()}
                         == {tuple(premier.json()["ordre"])}, message="ordre identique partout")
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


# ====================================================================== TLS (RG7)
TLS = Path(__file__).resolve().parents[2] / "tls"


@pytest.fixture
def tls_active(monkeypatch):
    if not (TLS / "serveur.key").exists():
        pytest.skip("certificats absents : sh tls/generer_certificats.sh")
    monkeypatch.setenv("TLS_CA", str(TLS / "ca.crt"))
    monkeypatch.setenv("TLS_CERT", str(TLS / "serveur.crt"))
    monkeypatch.setenv("TLS_CLE", str(TLS / "serveur.key"))


def test_grappe_en_tls_mutuel(tmp_path, tls_active):
    """Raft et l'anti-entropie fonctionnent sur des canaux gRPC chiffrés et authentifiés."""
    async def scenario():
        g = Grappe(tmp_path)
        for rid in g.ports:
            await g.demarrer(rid)
        await g.attendre_leader()
        await preparer_tontine(g, via="r2", n_membres=3)
        await g.requete("r1", "PUT", "/cotisations/c1", json=cotisation("m1"))
        await g.requete("r3", "PUT", "/cotisations/c2", json=cotisation("m2"))
        await g.attendre(lambda: set(lancer_soldes(g).values()) == {4000}, message="convergence en TLS")
        for rid in list(g.repliques):
            await g.arreter(rid)

    lancer(scenario())


def test_un_pair_sans_tls_est_refuse(tmp_path, tls_active):
    """Un client gRPC en clair (ou sans certificat de l'AC) ne peut pas parler à une réplique."""
    import grpc
    from tontinet.pb import tontinet_pb2 as pb
    from tontinet.pb import tontinet_pb2_grpc as pb_grpc

    async def scenario():
        g = Grappe(tmp_path)
        await g.demarrer("r1")
        async with grpc.aio.insecure_channel(f"127.0.0.1:{g.ports['r1']}") as canal:
            with pytest.raises(grpc.aio.AioRpcError) as e:
                await pb_grpc.RaftStub(canal).DemanderVote(pb.DemandeVote(), timeout=2)
            assert e.value.code() == grpc.StatusCode.UNAVAILABLE
        await g.arreter("r1")

    lancer(scenario())
