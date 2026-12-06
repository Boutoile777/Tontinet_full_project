"""Versions vectorielles et fiches de membres (module 3, leçon 3.1.3 ; module 4).

Le cas du cours : « Deux collecteurs modifient hors connexion le numéro de
téléphone du même membre. Au retour du réseau, le serveur compare les vecteurs
des deux modifications : s'ils sont incomparables, il y a conflit à résoudre ;
si l'un précède l'autre, la plus récente remplace simplement l'ancienne. »
"""
import itertools
import json

import pytest

from tontinet.domaine import horloge
from tontinet.domaine.crdt import RegistresMV
from tontinet.domaine.machine import MachineEtats
from tontinet.domaine.modeles import Adhesion, ErreurMetier
from tontinet.domaine.registre import Registre
from tontinet.stockage import Stockage


def v(**composantes) -> horloge.Version:
    return horloge.normaliser(composantes)


# ------------------------------------------------------------ horloges vectorielles
# Figure 3.3 du cours (composantes P1, P2, P3)
FIG_3_3 = {
    "a": v(P1=1), "b": v(P1=2), "c": v(P1=3, P2=2, P3=3), "d": v(P1=2, P2=1), "e": v(P1=2, P2=2),
    "f": v(P3=1), "g": v(P1=2, P2=2, P3=2), "h": v(P1=2, P2=2, P3=3),
}


@pytest.mark.parametrize("x, y, attendu", [
    ("a", "f", horloge.CONCURRENTES),  # exemple du cours : a ∥ f
    ("b", "h", horloge.AVANT),         # b → h
    ("b", "g", horloge.AVANT),         # activité 3.3 (1)
    ("f", "c", horloge.AVANT),         # (2)
    ("d", "f", horloge.CONCURRENTES),  # (3)
    ("e", "h", horloge.AVANT),         # (4)
    ("h", "e", horloge.APRES),
    ("g", "g", horloge.EGALES),
])
def test_comparaison_comme_dans_le_cours(x, y, attendu):
    assert horloge.comparer(FIG_3_3[x], FIG_3_3[y]) == attendu


def test_fusion_et_increment():
    assert horloge.fusionner(v(koffi=2), v(yao=1, koffi=1)) == v(koffi=2, yao=1)
    assert horloge.incrementer(v(koffi=2, yao=1), "yao") == v(koffi=2, yao=2)
    assert horloge.incrementer((), "koffi") == v(koffi=1)
    # Le contexte fusionné succède à chacune des versions fusionnées.
    m = horloge.fusionner(FIG_3_3["d"], FIG_3_3["f"])
    assert horloge.comparer(FIG_3_3["d"], m) == horloge.comparer(FIG_3_3["f"], m) == horloge.AVANT


# ------------------------------------------------------------ registre multi-valeurs
def fiche(tel, auteur, **version):
    return Adhesion(tontine="t", membre="awa", nom="Awa", telephone=tel, auteur=auteur, version=v(**version))


def test_fusion_commutative_associative_idempotente():
    base = fiche("0197000001", "koffi", koffi=1)
    par_koffi = fiche("0197000002", "koffi", koffi=2)
    par_yao = fiche("0196000003", "yao", koffi=1, yao=1)
    resolue = fiche("0197000002", "orga", koffi=2, yao=1, orga=1)
    elements = [base, par_koffi, par_yao, resolue]
    etats = {RegistresMV(p).etat() for p in itertools.permutations(elements)}
    assert etats == {RegistresMV([resolue]).etat()}
    partiel = [base, par_koffi, par_yao]
    etats = {RegistresMV(p).etat() for p in itertools.permutations(partiel)}
    assert etats == {RegistresMV([par_koffi, par_yao]).etat()}  # base remplacée, les deux concurrentes restent
    r = RegistresMV(partiel)
    assert r.fusionner(partiel) == set()  # idempotente : rien de nouveau


# ------------------------------------------------------------ cas métier sur deux répliques
@pytest.fixture
def machine():
    m = MachineEtats()
    m.appliquer({"op": "creer_tontine", "id": "t", "nom": "T", "montant": 2000, "nb_membres": 3})
    return m


def synchroniser(*registres):
    for _ in range(2):
        for a in registres:
            for b in registres:
                if a is not b:
                    a.fusionner(**b.etat())


def test_cas_du_cours_modifications_concurrentes_puis_reglement(machine):
    r1, r2 = Registre(machine), Registre(machine)
    r1.ecrire_membre("t", "awa", "Awa", "0197000001", collecteur="koffi")
    synchroniser(r1, r2)
    lu = r1.fiche("t", "awa")["contexte"]
    assert lu == {"koffi": 1}

    # Hors connexion, chacun à partir de la même lecture : modifications CONCURRENTES.
    assert r1.ecrire_membre("t", "awa", "Awa", "0197111111", collecteur="koffi", contexte=lu) == "nouvelle"
    assert r2.ecrire_membre("t", "awa", "Awa", "0196222222", collecteur="koffi", auteur="yao", contexte=lu) == "nouvelle"
    synchroniser(r1, r2)

    for r in (r1, r2):
        f = r.fiche("t", "awa")
        assert f["en_conflit"]
        assert sorted(x.telephone for x in f["versions"]) == ["0196222222", "0197111111"]  # rien n'est perdu
        assert f["contexte"] == {"koffi": 2, "yao": 1}
        assert r.membres_en_conflit("t") == ["awa"]
    assert r1.adhesions.etat() == r2.adhesions.etat()

    # L'organisatrice tranche, avec le contexte affiché : sa version succède aux deux.
    r1.ecrire_membre("t", "awa", "Awa", "0196222222", collecteur="koffi", auteur="orga",
                     contexte=r1.fiche("t", "awa")["contexte"])
    synchroniser(r1, r2)
    for r in (r1, r2):
        f = r.fiche("t", "awa")
        assert not f["en_conflit"] and [x.telephone for x in f["versions"]] == ["0196222222"]


def test_modification_causale_remplace_sans_conflit(machine):
    r1, r2, r3 = Registre(machine), Registre(machine), Registre(machine)
    r1.ecrire_membre("t", "awa", "Awa", "0197000001", collecteur="koffi")
    synchroniser(r1, r2)
    # Yao a VU la version de Koffi avant de modifier : sa version lui succède.
    r2.ecrire_membre("t", "awa", "Awa", "0196222222", auteur="yao", contexte=r2.fiche("t", "awa")["contexte"])
    # r3 reçoit d'abord la plus récente, puis l'ancienne : celle-ci est obsolète.
    r3.fusionner(**r2.etat())
    r3.fusionner(**r1.etat())
    synchroniser(r1, r2, r3)
    for r in (r1, r2, r3):
        f = r.fiche("t", "awa")
        assert not f["en_conflit"] and [x.telephone for x in f["versions"]] == ["0196222222"]


def test_ecriture_perimee_ignoree(machine):
    r = Registre(machine)
    r.ecrire_membre("t", "awa", "Awa", "0197000001", collecteur="koffi")
    r.ecrire_membre("t", "awa", "Awa", "0197000002", collecteur="koffi", contexte={"koffi": 1})
    # Un vieux message de Koffi (contexte vide) arrive en retard : il est dominé.
    assert r.ecrire_membre("t", "awa", "Awa", "0197000009", collecteur="koffi") == "obsolete"
    assert [x.telephone for x in r.fiche("t", "awa")["versions"]] == ["0197000002"]


def test_inscriptions_concurrentes_identiques_ne_sont_pas_un_conflit(machine):
    r1, r2 = Registre(machine), Registre(machine)
    r1.ecrire_membre("t", "awa", "Awa", "0197000001", collecteur="koffi", auteur="koffi")
    r2.ecrire_membre("t", "awa", "Awa", "0197000001", collecteur="koffi", auteur="yao")
    synchroniser(r1, r2)
    f = r1.fiche("t", "awa")
    assert len(f["versions"]) == 2 and not f["en_conflit"]
    assert len(r1.membres("t")) == 1


def test_reemission_idempotente_meme_sur_une_autre_replique(machine):
    r1, r2 = Registre(machine), Registre(machine)
    requete = dict(nom="Awa", telephone="0197000001", collecteur="koffi")
    assert r1.ecrire_membre("t", "awa", **requete) == "nouvelle"
    assert r1.ecrire_membre("t", "awa", **requete) == "doublon"
    assert r2.ecrire_membre("t", "awa", **requete) == "nouvelle"  # Nginx a rejoué ailleurs
    synchroniser(r1, r2)
    f = r1.fiche("t", "awa")
    assert len(f["versions"]) == 1 and f["contexte"] == {"koffi": 1}


def test_modification_apres_lancement_mais_pas_de_nouveau_membre(machine):
    r = Registre(machine)
    for m in ("a", "b", "c"):
        r.ecrire_membre("t", m, m.upper(), "0100000" + m)
    with pytest.raises(ErreurMetier) as e:
        r.ecrire_membre("t", "d", "D", "01000000")  # complète
    assert e.value.code == 409
    machine.appliquer({"op": "lancer", "tontine": "t", "ordre": ["a", "b", "c"]})
    # Changer de numéro reste possible pendant la tontine.
    assert r.ecrire_membre("t", "a", "A", "0199999999", contexte={"organisatrice": 1}) == "nouvelle"
    with pytest.raises(ErreurMetier) as e:
        r.ecrire_membre("t", "d", "D", "01000000")
    assert e.value.code == 409


# ------------------------------------------------------------ persistance
def test_conflit_survit_au_redemarrage(tmp_path, machine):
    chemin = str(tmp_path / "r.db")
    r1, r2 = Registre(machine, Stockage(chemin)), Registre(machine)
    r1.ecrire_membre("t", "awa", "Awa", "0197111111", collecteur="koffi")
    r2.ecrire_membre("t", "awa", "Awa", "0196222222", collecteur="koffi", auteur="yao")
    r1.fusionner(**r2.etat())
    relu = Registre(machine, Stockage(chemin))
    assert relu.fiche("t", "awa")["en_conflit"]
    assert relu.adhesions.etat() == r1.adhesions.etat()
    # Le règlement remplace aussi les versions sur disque.
    r1.ecrire_membre("t", "awa", "Awa", "0196222222", auteur="orga", contexte=r1.fiche("t", "awa")["contexte"])
    relu = Registre(machine, Stockage(chemin))
    assert [x.telephone for x in relu.fiche("t", "awa")["versions"]] == ["0196222222"]


def test_fiche_d_une_ancienne_version_relue_puis_remplacee(tmp_path, machine):
    """Une fiche écrite par la version précédente (sans vecteur) reste lisible ;
    la première modification la remplace, puisque tout vecteur domine le vecteur vide."""
    chemin = str(tmp_path / "r.db")
    s = Stockage(chemin)
    ancienne = {"tontine": "t", "membre": "awa", "nom": "Awa", "telephone": "0197000001", "collecteur": "koffi"}
    s.db.execute("INSERT INTO adhesion VALUES (?, ?)", ("t/awa", json.dumps(ancienne)))
    r = Registre(machine, s)
    assert r.fiche("t", "awa")["contexte"] == {}
    r.ecrire_membre("t", "awa", "Awa", "0197000002", collecteur="koffi")
    relu = Registre(machine, Stockage(chemin))
    f = relu.fiche("t", "awa")
    assert not f["en_conflit"] and [x.telephone for x in f["versions"]] == ["0197000002"]


# ---------------------------------------------------------------- prénom, âge, numéro masqué
def test_modifier_prenom_et_age_sans_connaitre_le_numero(machine):
    """Le collecteur ne voit qu'un numéro masqué (RG7) : il corrige le reste sans le renvoyer."""
    r = Registre(machine)
    r.ecrire_membre("t", "awa", "Awa", "0197000001", collecteur="koffi")
    lu = r.fiche("t", "awa")["contexte"]
    assert r.ecrire_membre("t", "awa", "Houngbo", collecteur="koffi", contexte=lu,
                           prenom="Awa", age=34) == "nouvelle"
    v = r.fiche("t", "awa")["versions"]
    assert len(v) == 1
    assert (v[0].nom, v[0].prenom, v[0].age, v[0].telephone) == ("Houngbo", "Awa", 34, "0197000001")
    # réémission identique : doublon (le numéro gardé est le même)
    assert r.ecrire_membre("t", "awa", "Houngbo", collecteur="koffi", contexte=lu,
                           prenom="Awa", age=34) == "doublon"


def test_inscription_sans_numero_refusee(machine):
    r = Registre(machine)
    with pytest.raises(ErreurMetier) as e:
        r.ecrire_membre("t", "zoe", "Zoé")
    assert e.value.code == 422


def test_prenom_et_age_passent_par_la_replication():
    from tontinet.replication import depuis_pb, vers_pb
    a = Adhesion(tontine="t", membre="awa", nom="Houngbo", telephone="0197000001",
                 prenom="Awa", age=34, auteur="koffi", version=(("koffi", 1),))
    b = depuis_pb(vers_pb("r1", {"cotisations": [], "adhesions": [a]}))["adhesions"][0]
    assert b == a
