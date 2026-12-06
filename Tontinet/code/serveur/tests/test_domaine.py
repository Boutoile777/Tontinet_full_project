"""Tests unitaires du domaine : G-Set, machine à états, registre.

Les versions vectorielles des fiches de membres sont testées dans test_horloges.py."""
import itertools

import pytest

from tontinet.domaine.crdt import GSet
from tontinet.domaine.machine import EN_COURS, FREQUENCES, LANCEE, MONTANT_MAX, OUVERT, TERMINEE, VERSE, MachineEtats
from tontinet.domaine.modeles import Cotisation, ErreurMetier
from tontinet.domaine.registre import Registre


def cot(i, membre="m1", tour=1, montant=2000, tontine="t"):
    return Cotisation(id=f"c{i}", tontine=tontine, tour=tour, membre=membre, montant=montant, collecteur="koffi")


# ------------------------------------------------------------ G-Set
def fusion(*etats):
    g = GSet()
    for e in etats:
        g.fusionner(e)
    return g.etat()


def test_gset_fusion_commutative_associative_idempotente():
    a, b, c = [cot(1), cot(2)], [cot(2), cot(3)], [cot(4)]
    assert fusion(a, b) == fusion(b, a)
    assert fusion(a, b, c) == fusion(c, b, a) == fusion(b, c, a)
    assert fusion(a, a) == fusion(a)


def test_gset_doublon_non_compte():
    g = GSet()
    assert g.ajouter(cot(1)) is True
    assert g.ajouter(cot(1)) is False
    assert len(g) == 1


def test_gset_conflit_de_contenu_deterministe():
    x = cot(1, montant=2000)
    y = cot(1, montant=3000)
    for ordre in itertools.permutations([x, y]):
        g = GSet(ordre)
        assert g.get("c1") == min(x, y, key=lambda e: str(sorted(e.vers_dict().items())))
        assert "c1" in g.conflits


def test_gset_conflit_converge_quel_que_soit_l_ordre():
    x, y = cot(1, montant=2000), cot(1, montant=3000)
    assert GSet([x, y]).etat() == GSet([y, x]).etat()


# ------------------------------------------------------------ machine à états
@pytest.fixture
def machine():
    m = MachineEtats()
    m.appliquer({"op": "creer_tontine", "id": "t", "nom": "T", "montant": 2000, "nb_membres": 3})
    return m


def test_creation_idempotente(machine):
    r = machine.appliquer({"op": "creer_tontine", "id": "t", "nom": "T", "montant": 2000, "nb_membres": 3})
    assert r["deja"] is True
    with pytest.raises(ErreurMetier) as e:
        machine.appliquer({"op": "creer_tontine", "id": "t", "nom": "T", "montant": 5000, "nb_membres": 3})
    assert e.value.code == 409


def test_frequences_et_montant_libre():
    """Toute fréquence de la liste, n'importe quel montant entier jusqu'au plafond."""
    m = MachineEtats()
    for i, f in enumerate(FREQUENCES):
        m.appliquer({"op": "creer_tontine", "id": f"t{i}", "nom": f, "montant": 2550, "nb_membres": 4, "frequence": f})
    assert {t["frequence"] for t in m.tontines.values()} == set(FREQUENCES)
    with pytest.raises(ErreurMetier):
        m.appliquer({"op": "creer_tontine", "id": "x", "nom": "X", "montant": 1000, "nb_membres": 4, "frequence": "HORAIRE"})
    with pytest.raises(ErreurMetier):
        m.appliquer({"op": "creer_tontine", "id": "y", "nom": "Y", "montant": MONTANT_MAX + 1, "nb_membres": 4})


def test_lancement(machine):
    with pytest.raises(ErreurMetier):
        machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["a", "b"]})  # pas 3 membres
    machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["a", "b", "c"]})
    t = machine.tontine("t")
    assert t["phase"] == LANCEE and t["tours"]["1"]["beneficiaire"] == "a"
    assert machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["a", "b", "c"]})["deja"]
    with pytest.raises(ErreurMetier) as e:
        machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["c", "b", "a"]})
    assert e.value.code == 409


def test_lancement_par_tirage_idempotent(machine):
    """Un tirage au sort est refait à chaque réémission : la machine le reconnaît
    comme doublon et renvoie l'ordre figé.

    Scénario réel : le leader répond 503 (pas de majorité dans les 5 s), mais la
    commande reste dans son journal et sera validée plus tard. Le client réessaie,
    avec un autre tirage. Les deux commandes sont appliquées l'une après l'autre."""
    premier = machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["b", "a", "c"], "tirage": True})
    assert premier == {"tontine": "t", "deja": False, "ordre": ["b", "a", "c"]}
    second = machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["c", "b", "a"], "tirage": True})
    assert second == {"tontine": "t", "deja": True, "ordre": ["b", "a", "c"]}
    assert machine.tontine("t")["ordre"] == ["b", "a", "c"]  # rien n'a changé
    # Un ordre EXPLICITE différent reste un conflit.
    with pytest.raises(ErreurMetier) as e:
        machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["c", "b", "a"]})
    assert e.value.code == 409


def test_versement_une_seule_fois(machine):
    machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["a", "b", "c"]})
    debut = {"op": "debut_versement", "tontine": "t", "tour": 1, "beneficiaire": "a", "montant": 6000}
    machine.appliquer(debut)
    assert machine.tour("t", 1)["etat"] == EN_COURS
    with pytest.raises(ErreurMetier) as e:  # vérification déclenchée deux fois : refusée (RG5)
        machine.appliquer(debut)
    assert e.value.code == 409
    machine.appliquer({"op": "fin_versement", "tontine": "t", "tour": 1})
    assert machine.tour("t", 1)["etat"] == VERSE
    assert machine.tour_courant("t") == 2
    with pytest.raises(ErreurMetier):
        machine.appliquer(debut)


def test_compensation_rouvre_le_tour(machine):
    machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["a", "b", "c"]})
    machine.appliquer({"op": "debut_versement", "tontine": "t", "tour": 1, "beneficiaire": "a", "montant": 6000})
    machine.appliquer({"op": "echec_versement", "tontine": "t", "tour": 1, "raison": "bloqué"})
    assert machine.tour("t", 1)["etat"] == OUVERT and machine.tour("t", 1)["echecs"] == 1


def test_tontine_terminee(machine):
    machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["a", "b", "c"]})
    for n in (1, 2, 3):
        machine.appliquer({"op": "debut_versement", "tontine": "t", "tour": n, "beneficiaire": "x", "montant": 1})
        machine.appliquer({"op": "fin_versement", "tontine": "t", "tour": n})
    assert machine.tontine("t")["phase"] == TERMINEE


def test_ordre_des_tours_respecte(machine):
    machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["a", "b", "c"]})
    with pytest.raises(ErreurMetier):
        machine.appliquer({"op": "debut_versement", "tontine": "t", "tour": 2, "beneficiaire": "b", "montant": 1})


# ------------------------------------------------------------ registre
@pytest.fixture
def registre(machine):
    r = Registre(machine)
    for m in "abc":
        r.ecrire_membre("t", m, nom=m.upper(), telephone="0100000" + m)
    machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["a", "b", "c"]})
    return r


def test_inscription_apres_lancement_refusee(registre):
    with pytest.raises(ErreurMetier) as e:
        registre.ecrire_membre("t", "d", nom="D", telephone="0199")
    assert e.value.code == 409


def test_enregistrement_idempotent(registre):
    assert registre.enregistrer(cot(1, "a")) == (False, 2000)
    assert registre.enregistrer(cot(1, "a")) == (True, 2000)  # réémission : pas de double comptage
    with pytest.raises(ErreurMetier) as e:
        registre.enregistrer(cot(1, "b"))  # même id, autre contenu
    assert e.value.code == 409


def test_controles_metier(registre):
    for c, code in [(cot(1, "a", montant=5000), 422), (cot(2, "zz"), 404), (cot(3, "a", tour=9), 404)]:
        with pytest.raises(ErreurMetier) as e:
            registre.enregistrer(c)
        assert e.value.code == code
    registre.enregistrer(cot(4, "a"))
    with pytest.raises(ErreurMetier) as e:
        registre.enregistrer(cot(5, "a"))  # le membre a déjà cotisé pour ce tour
    assert e.value.code == 409


def test_tour_complet(registre):
    for i, m in enumerate("abc"):
        assert not registre.tour_complet("t", 1)
        registre.enregistrer(cot(i, m))
    assert registre.tour_complet("t", 1) and registre.solde("t", 1) == 6000


def test_deux_cotisations_du_meme_membre_sur_deux_repliques(machine):
    """Deux collecteurs hors connexion saisissent une cotisation pour le même membre."""
    r1, r2 = Registre(machine), Registre(machine)
    for m in "abc":
        r1.ecrire_membre("t", m, nom=m, telephone="0100")
    machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["a", "b", "c"]})
    r1.enregistrer(cot(1, "a"))
    r2.enregistrer(cot(2, "a"))
    r1.fusionner(**r2.etat())
    r2.fusionner(**r1.etat())
    assert r1.solde("t", 1) == r2.solde("t", 1) == 2000  # compté une fois, partout
    assert [c.id for c in r1.doublons_membre("t", 1)] == ["c2"]


def test_base_d_une_ancienne_version_reste_lisible(tmp_path):
    """Une cotisation écrite avec l'ancien champ « mode » (paiement mobile) se relit sans erreur."""
    import json

    from tontinet.stockage import Stockage

    s = Stockage(str(tmp_path / "r.db"))
    ancienne = {"id": "c1", "tontine": "t", "tour": 1, "membre": "a", "montant": 2000,
                "mode": "especes", "collecteur": "koffi", "cree_le": ""}
    s.db.execute("INSERT INTO cotisation VALUES (?, ?)", ("c1", json.dumps(ancienne)))
    assert s.charger_elements("cotisation") == [cot(1, "a")]


def test_gagnant_d_un_conflit_ecrit_sur_disque(tmp_path, machine):
    """Après un redémarrage, la réplique relit la version gagnante, pas la perdante."""
    from tontinet.stockage import Stockage

    perdante, gagnante = sorted([cot(1, montant=3000), cot(1, montant=2000)],
                                key=lambda e: str(sorted(e.vers_dict().items())), reverse=True)
    s = Stockage(str(tmp_path / "r.db"))
    r = Registre(machine, s)
    r.fusionner(cotisations=[perdante])
    r.fusionner(cotisations=[gagnante])  # même identifiant, contenu différent
    choisie = r.cotisations.get("c1")
    relue = Registre(machine, Stockage(str(tmp_path / "r.db"))).cotisations.get("c1")
    assert relue == choisie
    # et c'est bien la même que choisirait une réplique qui les reçoit dans l'autre ordre
    assert GSet([gagnante, perdante]).get("c1") == choisie


# ---------------------------------------------------------------- signalements à l'organisatrice
def test_signalement_idempotent_replique_et_persiste(tmp_path, machine):
    from tontinet.domaine.modeles import Signalement
    from tontinet.replication import depuis_pb, vers_pb
    from tontinet.stockage import Stockage

    s = Signalement(id="s1", tontine="t", collecteur="koffi", membre="awa",
                    message="Numéro d'Awa modifié aussi par Yao", cree_le="2026-12-06T10:00")
    st = Stockage(str(tmp_path / "r1.db"))
    r1 = Registre(machine, st)
    assert r1.signaler(s) is False
    assert r1.signaler(s) is True  # renvoi : doublon
    with pytest.raises(ErreurMetier) as e:
        r1.signaler(Signalement(id="s1", tontine="t", collecteur="koffi", message="autre"))
    assert e.value.code == 409

    r2 = Registre(machine)
    r2.fusionner(**depuis_pb(vers_pb("r1", r1.etat())))  # anti-entropie (gRPC)
    assert r2.signalements_de("t") == [s]
    assert Registre(machine, Stockage(str(tmp_path / "r1.db"))).signalements_de("t") == [s]


# ---------------------------------------------------------------- inscription : NPI, règlement signé
def test_npi_quartier_profession_et_npi_garde(machine):
    from tontinet.domaine.modeles import masquer_npi
    r = Registre(machine)
    r.ecrire_membre("t", "awa", "Houngbo", telephone="0197000001", prenom="Awa", npi="1234567890",
                    quartier="Zogbo", profession="Couturière")
    lu = r.fiche("t", "awa")["contexte"]
    r.ecrire_membre("t", "awa", "Houngbo", prenom="Awa", contexte=lu, quartier="Fidjrossè",
                    profession="Couturière")  # ni numéro ni NPI : inchangés
    (v,) = r.fiche("t", "awa")["versions"]
    assert (v.npi, v.telephone, v.quartier) == ("1234567890", "0197000001", "Fidjrossè")
    assert masquer_npi(v.npi) == "*******890"


def test_engagement_idempotent_et_replique(tmp_path, machine):
    from tontinet.domaine.modeles import Engagement
    from tontinet.replication import depuis_pb, vers_pb
    from tontinet.stockage import Stockage

    e = Engagement(id="e1", tontine="t", membre="awa", reglement_version="1",
                   reglement_empreinte="a" * 64, signature_png="iVBORw0KGgoAAAANSUhEUg==", collecteur="koffi")
    r1 = Registre(machine, Stockage(str(tmp_path / "r1.db")))
    assert r1.engager(e) is False
    assert r1.engager(e) is True
    assert r1.a_signe("t", "awa") and not r1.a_signe("t", "yao")
    r2 = Registre(machine)
    r2.fusionner(**depuis_pb(vers_pb("r1", r1.etat())))
    assert r2.engagements_de("t") == [e]
    assert Registre(machine, Stockage(str(tmp_path / "r1.db"))).a_signe("t", "awa")
