#!/usr/bin/env python3
"""Fait exécuter leurs tests aux projets d'exemple test-alpha, test-beta et
test-gamma, et vérifie que chaque façon de lancer exécute exactement les
cas attendus.

Exécution : python3 autolisp-test/tests/test_projets_exemples.py [projet...]

Les trois projets ont les mêmes modules (O objet, P producteur,
C consommateur, D pilote) et les mêmes suites ; seule la disposition des
tests change :
  - test-alpha : tests/unitaire/<module>.lsp, tests/integration/flux.lsp ;
  - test-beta  : tests/test-unitaire-<module>.lsp, fichier de chargement
                 tests/test-tous.lsp par motif (tu:load-all) ;
  - test-gamma : src/test-<module>.lsp à côté des sources, fichier de
                 chargement tests/test-tous.lsp explicite.

Pour chaque projet : make test-place et make test-sources (emplacement d'une
nouvelle suite et sources chargées par les préludes), make test,
make test-unitaire, make test-integration,
make test-suite pour chaque suite, un cas seul (SUITE + ONLY), une suite par
ONLY, ONLY sans correspondance (échec attendu), rapport JUnit, et une copie
du projet dont une source est cassée (échec attendu, avec les cas en échec).
Mode alfe si alfe est présent, sinon direct ; sans clautolisp, tout est sauté.
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

RACINE = Path(__file__).resolve().parents[2]
AUTOLISP_TEST = RACINE / "autolisp-test"

CLAUTOLISP = os.environ.get("CLAUTOLISP_TEST_BIN") or shutil.which("clautolisp")
ALFE = shutil.which("alfe")
MAKE = shutil.which("make") or "make"
BASH = "/bin/bash" if Path("/bin/bash").exists() else (shutil.which("bash") or "bash")

CAS = {
    "objet": ["creation", "predicat", "modification"],
    "producteur": ["creation", "produire-un", "produire-plusieurs"],
    "consommateur": ["vide", "consommer-objet", "rejet"],
    "pilote": ["bilan", "aucun-objet"],
    "integration": ["flux-complet", "flux-avec-intrus", "bilan-flux"],
}
UNITAIRES = ["objet", "producteur", "consommateur", "pilote"]

# Sélecteur SUITE= de chaque suite, et nombre de processus (groupes) de « make test ».
PROJETS = {
    "test-alpha": {
        "suite": {**{m: f"unitaire/{m}" for m in UNITAIRES}, "integration": "integration/flux"},
        "groupes_defaut": 2,
        "source_cassee": "src/objet.lsp",
        "place": [("suite", "tests/unitaire/nouveau.lsp"),
                  ("prelude", "tests/_prelude.lsp")],
    },
    "test-beta": {
        "suite": {**{m: f"test-unitaire-{m}" for m in UNITAIRES},
                  "integration": "test-integration-flux"},
        "groupes_defaut": 1,
        "source_cassee": "src/objet.lsp",
        # Le manifeste tests/test-tous.lsp charge test-unitaire-* par motif.
        "place": [("suite", "tests/test-unitaire-nouveau.lsp"),
                  ("prelude", "tests/_prelude.lsp")],
    },
    "test-gamma": {
        "suite": {**{m: f"src/test-{m}" for m in UNITAIRES}, "integration": "src/test-integration"},
        "groupes_defaut": 1,
        "source_cassee": "src/objet.lsp",
        # Suites nommées dans le Makefile, et chargées nommément par le
        # manifeste tests/test-tous.lsp.
        "place": [("suite", "src/test-nouveau.lsp"),
                  ("prelude", "tests/_prelude.lsp"),
                  ("declare", "AUTOLISP_TEST_SUITES_unitaire", "src/test-nouveau"),
                  ("register", "tests/test-tous.lsp", '(tu:load-test "src/test-nouveau.lsp")')],
    },
}
SOURCES = {"src/objet.lsp", "src/producteur.lsp", "src/consommateur.lsp", "src/pilote.lsp"}

LIGNE_CAS = re.compile(r"^(OK|FAIL|ERROR|ABORT|SKIP)\s+\[([^\]]+)\]\s+(.+?)(?: -- .*)?\s*$")
LIGNE_BILAN = re.compile(r"^==== .+ ==== Total: (\d+)\s+OK: (\d+)\s+FAIL: (\d+)\s+ERROR: (\d+)")


def cas(*suites):
    return {(s, c) for s in suites for c in CAS[s]}


def analyser(sortie):
    """Cas exécutés par état, et bilans « ==== projet ==== » (un par groupe)."""
    etats = {}
    for ligne in sortie.splitlines():
        m = LIGNE_CAS.match(ligne)
        if m:
            etats.setdefault(m.group(1), set()).add((m.group(2), m.group(3)))
    bilans = [tuple(int(x) for x in m.groups())
              for m in map(LIGNE_BILAN.match, sortie.splitlines()) if m]
    return etats, bilans


@unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
class ProjetExemple(unittest.TestCase):
    projet = None

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix=f"autolisp-{cls.projet}-")
        cls.dossier = RACINE / cls.projet
        cls.config = PROJETS[cls.projet]

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def make(self, *args, dossier=None):
        """Lance make dans le projet tel qu'il est versionné : son Makefile
        trouve autolisp-test par son propre AUTOLISP_TEST_DIR. Une copie hors
        du dépôt (dossier=) reçoit le chemin d'autolisp-test."""
        commande = [MAKE, "-s", "-C", str(dossier or self.dossier),
                    f"AUTOLISP_TEST_BASH={BASH}",
                    f"AUTOLISP_TEST_WORKDIR_ROOT={self.tmp.name}/workdir",
                    f"CLAUTOLISP={CLAUTOLISP}"]
        if dossier:
            commande.append(f"AUTOLISP_TEST_DIR={AUTOLISP_TEST}")
        if not ALFE:
            commande.append("VIA=direct")
        return subprocess.run(commande + list(args), capture_output=True, text=True,
                              encoding="utf-8", errors="replace")

    def executer(self, attendus, *args, processus=1):
        """Lance make, exige un succès et exactement les cas attendus, tous OK."""
        r = self.make(*args)
        trace = f"make {' '.join(args)}\n{r.stdout}\n{r.stderr}"
        self.assertEqual(r.returncode, 0, trace)
        etats, bilans = analyser(r.stdout)
        self.assertEqual(etats.get("OK", set()), attendus, trace)
        self.assertEqual({k: v for k, v in etats.items() if k != "OK"}, {}, trace)
        self.assertEqual(len(bilans), processus, trace)
        self.assertEqual(sum(b[0] for b in bilans), len(attendus), trace)
        self.assertEqual(sum(b[1] for b in bilans), len(attendus), trace)
        return r

    def test_tous(self):
        self.executer(cas(*CAS), "test", processus=self.config["groupes_defaut"])

    def test_unitaire(self):
        self.executer(cas(*UNITAIRES), "test-unitaire")

    def test_integration(self):
        self.executer(cas("integration"), "test-integration")

    def test_chaque_suite(self):
        for suite, selecteur in self.config["suite"].items():
            with self.subTest(suite=suite):
                self.executer(cas(suite), "test-suite", f"SUITE={selecteur}")

    def test_cas_seul(self):
        self.executer({("objet", "creation")}, "test-suite",
                      f"SUITE={self.config['suite']['objet']}", "ONLY=objet/creation")
        self.executer({("integration", "flux-avec-intrus")}, "test-integration",
                      "ONLY=integration/flux-avec-intrus")

    def test_only_sur_tous_les_groupes(self):
        n = self.config["groupes_defaut"]
        self.executer(cas("producteur"), "test", "ONLY=producteur", processus=n)
        self.executer({("pilote", "bilan"), ("integration", "bilan-flux")},
                      "test", "ONLY=*/bilan*", processus=n)

    def test_only_sans_correspondance(self):
        r = self.make("test", "ONLY=inexistant")
        self.assertNotEqual(r.returncode, 0, r.stdout + r.stderr)
        etats, _ = analyser(r.stdout)
        if self.config["groupes_defaut"] > 1:
            # Chaque groupe tolère de ne rien retenir ; le pilote refuse l'ensemble.
            self.assertIn("ne retient aucun test dans aucun groupe", r.stderr)
            self.assertEqual(etats, {}, r.stdout)
        else:
            # Un seul groupe : le harnais signale le filtre vide comme erreur.
            self.assertIn("aucun test ne correspond a inexistant", r.stdout + r.stderr)
            self.assertEqual(etats, {"ERROR": {("(chargement)", "(ONLY)")}}, r.stdout)

    def test_only_et_junit(self):
        """ONLY sur tous les groupes avec JUnit : un groupe sans test retenu
        n'écrit pas de rapport, sans échec ; les autres écrivent le leur."""
        junit = Path(self.tmp.name) / "junit-only"
        self.executer(cas("producteur"), "test", "ONLY=producteur", f"JUNIT_DIR={junit}",
                      processus=self.config["groupes_defaut"])
        rapports = list(junit.glob("*.xml"))
        self.assertEqual(sum(f.read_text(encoding="utf-8").count("<testcase") for f in rapports),
                         len(cas("producteur")), rapports)

    def test_junit(self):
        junit = Path(self.tmp.name) / "junit"
        self.executer(cas(*UNITAIRES), "test-unitaire", f"JUNIT_DIR={junit}")
        rapport = junit / f"{self.projet}-unitaire-clautolisp.xml"
        self.assertTrue(rapport.is_file(), rapport)
        self.assertEqual(rapport.read_text(encoding="utf-8").count("<testcase"),
                         len(cas(*UNITAIRES)))

    def test_liste(self):
        r = self.make("test-list", "SUITE=unitaire integration")
        self.assertEqual(r.returncode, 0, r.stderr)
        fichiers = [l.split("\t")[2] for l in r.stdout.splitlines()
                    if l.split("\t")[1:2] == ["suite"] or l.split("\t")[1:2] == ["manifest"]]
        for suite, selecteur in self.config["suite"].items():
            self.assertTrue(any(f.endswith(selecteur.split("/")[-1] + ".lsp") for f in fichiers),
                            (suite, fichiers))

    def test_place(self):
        """make test-place indique où écrire une suite selon la disposition."""
        r = self.make("test-place", "GROUP=unitaire", "NEW=nouveau")
        self.assertEqual(r.returncode, 0, r.stderr)
        lignes = [tuple(l.split("\t")[1:]) for l in r.stdout.splitlines() if l.strip()]
        self.assertEqual(lignes, self.config["place"])

    def test_sources(self):
        """make test-sources liste le prélude et les quatre sources, sans échec."""
        r = self.make("test-sources", "SUITE=unitaire")
        self.assertEqual(r.returncode, 0, r.stderr)
        lignes = [tuple(l.split("\t")[1:]) for l in r.stdout.splitlines() if l.strip()]
        self.assertEqual(lignes[0], ("source", "tests/_prelude.lsp"))
        self.assertEqual({p for k, p in lignes[1:]}, SOURCES)
        self.assertEqual({k for k, _ in lignes}, {"source"})

    def test_source_cassee(self):
        """Une régression dans O fait échouer make et nomme les cas touchés."""
        copie = Path(self.tmp.name) / "copie" / self.projet
        shutil.copytree(self.dossier, copie, ignore=shutil.ignore_patterns(".autolisp-workdir"))
        source = copie / self.config["source_cassee"]
        texte = source.read_bytes().decode("utf-8")
        avant = '(objet-attribut objet "valeur"))'
        self.assertEqual(texte.count(avant), 1)
        source.write_bytes(texte.replace(avant, '(* 2 (objet-attribut objet "valeur")))')
                           .encode("utf-8"))
        r = self.make("test", dossier=copie)
        self.assertNotEqual(r.returncode, 0, r.stdout)
        etats, _ = analyser(r.stdout)
        self.assertIn(("objet", "creation"), etats.get("FAIL", set()), r.stdout)
        self.assertIn(("integration", "flux-complet"), etats.get("FAIL", set()), r.stdout)
        self.assertIn(("producteur", "creation"), etats.get("OK", set()), r.stdout)


def classes(noms):
    for nom in noms:
        if nom not in PROJETS:
            raise SystemExit(f"projet inconnu : {nom} (connus : {', '.join(PROJETS)})")
        yield type(nom.replace("-", "_"), (ProjetExemple,), {"projet": nom})


if __name__ == "__main__":
    noms = sys.argv[1:] or list(PROJETS)
    suite = unittest.TestSuite()
    for c in classes(noms):
        suite.addTests(unittest.defaultTestLoader.loadTestsFromTestCase(c))
    resultat = unittest.TextTestRunner(verbosity=2).run(suite)
    sys.exit(0 if resultat.wasSuccessful() else 1)
