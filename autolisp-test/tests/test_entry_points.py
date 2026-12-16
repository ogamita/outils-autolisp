#!/usr/bin/env python3
"""Vérifie les points d'entrée autolisp-test.mk / autolisp-test-run.sh.

Exécution : python3 autolisp-test/tests/test_entry_points.py

Un projet d'exemple est construit dans un répertoire temporaire : groupes en
répertoire (avec sous-groupe et fichiers « _ » exclus), groupes à plat (plus
long préfixe, manifeste, suite hors de tests/), ancien point d'entrée
utilisé comme manifeste, groupe en échec, crochets et lanceur factice du
mode scr.

Couvre : la résolution (make test-list, sous GNU Make 3.81 et 4.x si
présents), l'emplacement d'une nouvelle suite (make test-place) dans chaque
disposition, les sources chargées par les préludes (make test-sources), l'exécution sous clautolisp en modes alfe et direct avec les
options par défaut de l'inclusion, le chargement unique des préludes, ONLY,
la propagation des échecs, JUnit, les crochets et le mode scr. Ce qui
manque sur la machine (clautolisp, alfe, gmake) est sauté, pas échoué.
"""

import os
import shutil
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

RACINE = Path(__file__).resolve().parents[2]
MK = RACINE / "autolisp-test" / "autolisp-test.mk"

CLAUTOLISP = os.environ.get("CLAUTOLISP_TEST_BIN") or shutil.which("clautolisp")
ALFE = shutil.which("alfe")
GMAKE = shutil.which("gmake")
MAKE = shutil.which("make")
# bash 3.2 de macOS quand il existe : c'est la version la plus contraignante.
BASH = "/bin/bash" if Path("/bin/bash").exists() else (shutil.which("bash") or "bash")


def suite(nom, *tests):
    corps = "".join(f'(deftest "{t}" (lambda () {c}))\n' for t, c in tests)
    return f'(defsuite "{nom}")\n(in-suite "{nom}")\n{corps}'


FICHIERS = {
    "tests/_prelude.lsp":
        '(setq *racine-n* (1+ (if (boundp (quote *racine-n*)) (eval (quote *racine-n*)) 0)))\n',
    "tests/foo/_prelude.lsp":
        '(setq *foo-n* (1+ (if (boundp (quote *foo-n*)) (eval (quote *foo-n*)) 0)))\n'
        "(defun foo-double (x) (* 2 x))\n",
    "tests/foo/a.lsp": suite("foo-a", ("double", "(is-equal 4 (foo-double 2))"),
                             ("autre", "(is t)")),
    "tests/foo/b.lsp": suite("foo-b", ("preludes-une-fois",
                                       "(is (and (= *racine-n* 1) (= *foo-n* 1)))")),
    "tests/foo/lent/_prelude.lsp": "(setq *lent-charge* t)\n",
    "tests/foo/lent/gros.lsp": suite("foo-lent", ("prelude-lent", "(is *lent-charge*)")),
    "tests/foo/_donnees/donnee.lsp": suite("jamais", ("donnee", "(is nil)")),
    "tests/foo/_brouillon.lsp": suite("jamais2", ("brouillon", "(is nil)")),
    "tests/_prelude-unitaire.lsp": "(defun unit-carre (x) (* x x))\n",
    "tests/test-unitaire-bornage.lsp": suite("bornage", ("carre", "(is-equal 9 (unit-carre 3))")),
    "tests/test-unitaire-voies.lsp": suite("voies", ("ok", "(is t)")),
    "src/test-unitaire-hors.lsp": suite("hors", ("carre", "(is-equal 4 (unit-carre 2))")),
    "tests/test-cad-entites.lsp": suite("entites", ("ok", "(is t)")),
    "tests/test-cad-activex-doc.lsp": suite("doc", ("ok", "(is t)")),
    "tests/_prelude-man.lsp": "(setq *man-prelude* t)\n",
    "tests/test-man.lsp": '(tu:load-test "src/test-man-x.lsp")\n',
    "src/test-man-x.lsp": suite("man-x", ("prelude", "(is *man-prelude*)")),
    # Ancien point d'entrée complet, comme tests/test-unitaire.lsp de schms.
    "tests/test-legacy.lsp": textwrap.dedent("""\
        (setq *tu:repo-dir* (vl-filename-directory (vl-filename-directory *tu:self-override*)))
        (load (strcat *outils-autolisp-root* "/autolisp-test/test-runner.lsp"))
        (tu:load-test "legacy-suites/s.lsp")
        (princ)
        """),
    "legacy-suites/s.lsp": suite("legacy", ("ok", "(is t)")),
    "src/test-legacy-extra.lsp": suite("legacy-extra", ("ok", "(is t)")),
    "tests/vide/_seul.lsp": suite("jamais3", ("seul", "(is nil)")),
    "tests/_prelude-legacyko.lsp": '(tu:load "absent-pour-le-test.lsp")\n',
    "tests/test-legacyko.lsp": textwrap.dedent("""\
        (setq *tu:repo-dir* (vl-filename-directory (vl-filename-directory *tu:self-override*)))
        (load (strcat *outils-autolisp-root* "/autolisp-test/test-runner.lsp"))
        (tu:load-test "legacy-suites/s.lsp")
        (princ)
        """),
    # Groupe à suites nommées (à côté des sources), groupe à motif, et
    # manifeste « tout » : motif pour unitaire, liste nommée pour cote.
    "src/test-cote-a.lsp": suite("cote-a", ("ok", "(is t)")),
    "src/test-cote-b.lsp": suite("cote-b", ("ok", "(is t)")),
    "src/glob-un.lsp": suite("glob-un", ("ok", "(is t)")),
    "tests/test-tout.lsp": textwrap.dedent("""\
        ; (tu:load-test "src/commentaire.lsp") n'est pas lu.
        (tu:load-all "tests/test-unitaire-*.lsp" '(loader tu:load-test))
        (tu:load-test "src/test-cote-a.lsp")
        (tu:load-test "src/test-cote-b.lsp")
        (princ)
        """),
    # Préludes qui chargent des sources par tu:require, tu:load-all (avec
    # exclusion et motif vide) et tu:load imbriqué.
    "tests/sources/_prelude.lsp": textwrap.dedent("""\
        (tu:require "lib/a.lsp")
        (tu:load-all "lib/m-*.lsp" '(exclude "lib/m-exclu.lsp"))
        (tu:require "lib/a.lsp")
        (tu:load-all "lib/aucun-*.lsp" nil)
        (tu:load "lib/absent.lsp")
        (princ)
        """),
    "tests/sources/s.lsp": suite("sources", ("ok", "(is (sources-b))")),
    "lib/a.lsp": '(tu:load "lib/b.lsp")\n(defun sources-a () t)\n',
    "lib/b.lsp": "(defun sources-b () t)\n",
    "lib/m-1.lsp": "(defun sources-m1 () t)\n",
    "lib/m-2.lsp": "(defun sources-m2 () t)\n",
    "lib/m-exclu.lsp": "(setq *jamais-charge* t)\n",
    "tests/rouge/f.lsp": suite("rouge", ("echoue", '(is nil "attendu")'), ("passe", "(is t)")),
    "tests/crochet/c.lsp": suite("crochet", ("variable", "(is-equal 42 *variable-crochet*)")),
    "tests/scr/s.lsp": suite("scr-a", ("un", "(is t)"), ("deux", "(is-equal 2 (+ 1 1))")),
    "hooks/crochet.sh": textwrap.dedent("""\
        crochet_prepare() {
            [ "$TU_GROUP" = crochet ] || return 0
            tu_add_lisp -x '(setq *variable-crochet* 42)'
            : >"$TU_WORKDIR/prepare.marque"
        }
        crochet_check() {
            [ "$TU_GROUP" = crochet ] || return 0
            [ -f "$TU_WORKDIR/prepare.marque" ]
        }
        # Lanceur factice du mode scr : exécute le script de phase 1 puis, dans
        # la même session, les lignes Lisp du script écrit par le harnais.
        faux_lanceur() {
            local scr=$2 wd=$3 line args=()
            while IFS= read -r line; do
                line=${line%$'\\r'}
                case $line in
                    _.SCRIPT) break ;;
                    "("*) args+=(-x "$line") ;;
                esac
            done <"$scr"
            "$CLAUTOLISP_BIN" --no-init -q --host nihil "${args[@]}" \\
                -x "(progn (setq tu-f (open \\"$wd/tests.scr\\" \\"r\\")) (while (setq tu-l (read-line tu-f)) (if (= (substr tu-l 1 1) \\"(\\") (eval (read tu-l)))) (close tu-f))" \\
                -x '(quit)'
        }
        tu_on prepare crochet_prepare
        tu_on check crochet_check
        tu_launcher faux faux_lanceur
        """),
    "Makefile": textwrap.dedent(f"""\
        .PHONY:: help
        help::
        \t@echo "Aide du projet DEMO"
        AUTOLISP_TEST_GROUPS = foo unitaire cad cad-activex man legacy legacyko rouge crochet scr vide cote glob tout sources
        AUTOLISP_TEST_SUITES_cote = src/test-cote-a src/test-cote-b
        AUTOLISP_TEST_SUITES_glob = src/glob-*.lsp
        AUTOLISP_TEST_DEFAULT_GROUPS = foo unitaire
        AUTOLISP_TEST_PROJECT = DEMO
        AUTOLISP_TEST_HOOKS = hooks/crochet.sh
        AUTOLISP_TEST_VIA_scr = faux
        include {MK.as_posix()}
        """),
}


class EntryPoints(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="autolisp-test-ep-")
        cls.projet = Path(cls.tmp.name).resolve() / "demo"
        for chemin, contenu in FICHIERS.items():
            f = cls.projet / chemin
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(contenu, encoding="utf-8")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def make(self, *args, make=None, env=None):
        commande = [make or MAKE, "-s", f"AUTOLISP_TEST_BASH={BASH}", *args]
        if CLAUTOLISP:
            commande.append(f"CLAUTOLISP={CLAUTOLISP}")
        return subprocess.run(commande, cwd=self.projet, capture_output=True, text=True,
                              env={**os.environ, **(env or {})})

    def selection(self, suite_arg, make=None):
        r = self.make("test-list", f"SUITE={suite_arg}", make=make)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        lignes = [l.split("\t") for l in r.stdout.splitlines() if l.strip()]
        return [(g, k, p) for g, k, p in lignes if k != "engine"], lignes

    # --- Résolution ---------------------------------------------------------

    def verifier_resolution(self, make):
        sel, _ = self.selection("foo", make)
        self.assertEqual(sel, [
            ("foo", "prelude", "tests/_prelude.lsp"),
            ("foo", "prelude", "tests/foo/_prelude.lsp"),
            ("foo", "suite", "tests/foo/a.lsp"),
            ("foo", "suite", "tests/foo/b.lsp"),
            ("foo", "prelude", "tests/foo/lent/_prelude.lsp"),
            ("foo", "suite", "tests/foo/lent/gros.lsp"),
        ])
        sel, _ = self.selection("foo/lent/gros", make)
        self.assertEqual([p for _, _, p in sel], [
            "tests/_prelude.lsp", "tests/foo/_prelude.lsp",
            "tests/foo/lent/_prelude.lsp", "tests/foo/lent/gros.lsp"])
        sel, _ = self.selection("test-unitaire-bornage", make)
        self.assertEqual(sel, [
            ("unitaire", "prelude", "tests/_prelude.lsp"),
            ("unitaire", "prelude", "tests/_prelude-unitaire.lsp"),
            ("unitaire", "suite", "tests/test-unitaire-bornage.lsp")])
        sel, _ = self.selection("unitaire", make)
        self.assertEqual([p for _, k, p in sel if k == "suite"], [
            "tests/test-unitaire-bornage.lsp", "tests/test-unitaire-voies.lsp"])
        # Plus long préfixe : test-cad-activex-doc appartient à cad-activex.
        sel, _ = self.selection("cad", make)
        self.assertEqual([p for _, k, p in sel if k == "suite"], ["tests/test-cad-entites.lsp"])
        sel, _ = self.selection("test-cad-activex-doc", make)
        self.assertEqual(sel[-1], ("cad-activex", "suite", "tests/test-cad-activex-doc.lsp"))
        # Suite hors de tests/, groupe déduit du nom.
        sel, _ = self.selection("src/test-unitaire-hors", make)
        self.assertEqual(sel[-1], ("unitaire", "suite", "src/test-unitaire-hors.lsp"))
        self.assertIn(("unitaire", "prelude", "tests/_prelude-unitaire.lsp"), sel)
        # Manifeste.
        sel, _ = self.selection("man", make)
        self.assertEqual(sel[-1], ("man", "manifest", "tests/test-man.lsp"))
        # Motif et plusieurs groupes.
        sel, _ = self.selection("foo/[ab] test-cad-entites", make)
        self.assertEqual([(g, p) for g, k, p in sel if k == "suite"], [
            ("foo", "tests/foo/a.lsp"), ("foo", "tests/foo/b.lsp"),
            ("cad", "tests/test-cad-entites.lsp")])
        # Un motif n'échappe pas à l'exclusion des noms en « _ ».
        sel, _ = self.selection("foo/*", make)
        self.assertEqual([p for _, k, p in sel if k == "suite"], [
            "tests/foo/a.lsp", "tests/foo/b.lsp", "tests/foo/lent/gros.lsp"])
        # Manifeste et suite dans le même groupe : le manifeste d'abord.
        sel, _ = self.selection("src/test-legacy-extra legacy", make)
        self.assertEqual([(k, p) for _, k, p in sel], [
            ("prelude", "tests/_prelude.lsp"),
            ("manifest", "tests/test-legacy.lsp"),
            ("suite", "src/test-legacy-extra.lsp")])
        # Répertoire de groupe sans suite : erreur, pas de succès vide.
        r = self.make("test-list", "SUITE=vide", make=make)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("aucune suite", r.stderr)
        # Rien ne correspond.
        r = self.make("test-list", "SUITE=inexistant", make=make)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("aucun fichier", r.stderr)

    def test_resolution_make(self):
        self.verifier_resolution(MAKE)

    @unittest.skipUnless(GMAKE, "gmake absent")
    def test_resolution_gmake(self):
        self.verifier_resolution(GMAKE)

    def test_ambiguite(self):
        (self.projet / "tests/amb").mkdir(exist_ok=True)
        (self.projet / "tests/amb/x.lsp").write_text(suite("amb", ("ok", "(is t)")))
        (self.projet / "tests/test-amb.lsp").write_text(suite("amb2", ("ok", "(is t)")))
        try:
            r = self.make("test-list", "AUTOLISP_TEST_GROUPS=amb", "SUITE=amb")
            self.assertNotEqual(r.returncode, 0)
            self.assertIn("ambigu", r.stderr)
        finally:
            (self.projet / "tests/test-amb.lsp").unlink()
            shutil.rmtree(self.projet / "tests/amb")

    def test_moteur_et_alias(self):
        r = self.make("test-groups", "AUTOLISP_TEST_OPTIONS_cad_activex_clautolisp=--host cador",
                      "AUTOLISP_TEST_CAD_rouge=bricscad")
        self.assertEqual(r.returncode, 0, r.stderr)
        groupes = {l.split()[0]: l.split()[1:] for l in r.stdout.splitlines()}
        self.assertEqual(groupes["cad-activex"], ["clautolisp", "alfe", "--host", "cador"])
        self.assertEqual(groupes["rouge"], ["bricscad", "alfe", "--mode", "batch"])
        self.assertEqual(groupes["foo"][:2], ["clautolisp", "alfe"])
        # CAD de la ligne de commande : prioritaire sur le défaut du groupe.
        r = self.make("test-groups", "AUTOLISP_TEST_CAD_rouge=bricscad", "CAD=autocad")
        groupes = {l.split()[0]: l.split()[1:] for l in r.stdout.splitlines()}
        self.assertEqual(groupes["rouge"][:3], ["autocad", "alfe", "--mode"])

    def test_help(self):
        r = self.make("help")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(r.stdout.startswith("Aide du projet DEMO"), r.stdout)
        self.assertIn("make test-suite SUITE=", r.stdout)

    # --- Emplacement d'une nouvelle suite (make test-place) -------------------

    def place(self, groupe, nom):
        r = self.make("test-place", f"GROUP={groupe}", f"NEW={nom}")
        return r, [tuple(l.split("\t")[1:]) for l in r.stdout.splitlines() if l.strip()]

    def place_ok(self, groupe, nom):
        r, lignes = self.place(groupe, nom)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return lignes

    def test_place_repertoire(self):
        self.assertEqual(self.place_ok("foo", "nouveau"), [
            ("suite", "tests/foo/nouveau.lsp"),
            ("prelude", "tests/_prelude.lsp"),
            ("prelude", "tests/foo/_prelude.lsp")])
        self.assertEqual(self.place_ok("foo", "lent/autre")[-1],
                         ("prelude", "tests/foo/lent/_prelude.lsp"))

    def test_place_plat(self):
        # Le manifeste « tout » couvre test-unitaire-* par motif : rien à inscrire.
        self.assertEqual(self.place_ok("unitaire", "nouveau.lsp"), [
            ("suite", "tests/test-unitaire-nouveau.lsp"),
            ("prelude", "tests/_prelude.lsp"),
            ("prelude", "tests/_prelude-unitaire.lsp")])

    def test_place_plus_long_prefixe(self):
        r, _ = self.place("cad", "activex-x")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("appartiendrait au groupe cad-activex", r.stderr)

    def test_place_manifeste(self):
        self.assertEqual(self.place_ok("man", "y"), [
            ("suite", "tests/test-man-y.lsp"),
            ("prelude", "tests/_prelude.lsp"),
            ("prelude", "tests/_prelude-man.lsp"),
            ("register", "tests/test-man.lsp", '(tu:load-test "tests/test-man-y.lsp")')])

    def test_place_suites_nommees(self):
        self.assertEqual(self.place_ok("cote", "c"), [
            ("suite", "src/test-cote-c.lsp"),
            ("prelude", "tests/_prelude.lsp"),
            ("declare", "AUTOLISP_TEST_SUITES_cote", "src/test-cote-c"),
            ("register", "tests/test-tout.lsp", '(tu:load-test "src/test-cote-c.lsp")')])
        # Un motif dans AUTOLISP_TEST_SUITES_glob : ni déclaration ni inscription.
        self.assertEqual(self.place_ok("glob", "deux"), [
            ("suite", "src/glob-deux.lsp"), ("prelude", "tests/_prelude.lsp")])

    def test_place_refus(self):
        for groupe, nom, message in [("inconnu", "x", "non déclaré"),
                                     ("foo", "_brouillon", "invalide"),
                                     ("foo", "../x", "invalide"),
                                     ("foo", "a*", "invalide"),
                                     ("unitaire", "sous/x", "sans « / »")]:
            r, _ = self.place(groupe, nom)
            self.assertNotEqual(r.returncode, 0, (groupe, nom))
            self.assertIn(message, r.stderr, (groupe, nom))
        r = self.make("test-place", "GROUP=foo")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("NEW=", r.stderr)

    def test_place_existante(self):
        r, lignes = self.place("foo", "a")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(lignes[0], ("suite", "tests/foo/a.lsp"))
        self.assertIn("existe déjà", r.stderr)

    # --- Sources chargées par les préludes (make test-sources) ----------------

    ATTENDU_SOURCES = [
        ("source", "tests/_prelude.lsp"),
        ("source", "tests/sources/_prelude.lsp"),
        ("source", "lib/a.lsp"),
        ("source", "lib/b.lsp"),
        ("source", "lib/m-1.lsp"),
        ("source", "lib/m-2.lsp"),
        ("failed", "lib/absent.lsp"),
    ]

    def sources(self, *args):
        r = self.make("test-sources", *args)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return r, [tuple(l.split("\t")[1:]) for l in r.stdout.splitlines() if l.strip()]

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_sources(self):
        _, lignes = self.sources("SUITE=sources")
        self.assertEqual([l[:2] for l in lignes[:-1]], self.ATTENDU_SOURCES)
        dernier = lignes[-1]
        self.assertEqual(dernier[:2], ("failed", "lib/aucun-*.lsp"))
        self.assertIn("aucun fichier", dernier[2])
        self.assertNotIn("m-exclu", str(lignes))
        # Aucune suite n'est chargée, aucun test n'est lancé.
        self.assertFalse(any("tests/sources/s.lsp" in l for l in lignes))

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_sources_moteur_cao(self):
        r, lignes = self.sources("SUITE=sources", "AUTOLISP_TEST_CAD_sources=bricscad",
                                 "AUTOLISP_TEST_SOURCES_OPTIONS=--host nihil")
        self.assertIn("sources lues sous clautolisp (--host nihil)", r.stderr)
        self.assertEqual([l[:2] for l in lignes[:-1]], self.ATTENDU_SOURCES)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_sources_par_groupe(self):
        _, lignes = self.sources("SUITE=test-unitaire-bornage")
        self.assertEqual(lignes, [("source", "tests/_prelude.lsp"),
                                  ("source", "tests/_prelude-unitaire.lsp")])


    # --- Exécution ----------------------------------------------------------

    def run_ok(self, *args):
        r = self.make(*args)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return r.stdout

    @unittest.skipUnless(CLAUTOLISP and ALFE, "clautolisp ou alfe absent")
    def test_groupe_alfe_defaut(self):
        junit = Path(self.tmp.name) / "junit"
        sortie = self.run_ok("test-foo", f"JUNIT_DIR={junit}")
        self.assertIn("==== DEMO ==== Total: 4  OK: 4  FAIL: 0  ERROR: 0", sortie)
        self.assertNotIn("jamais", sortie)
        self.assertTrue((junit / "DEMO-foo-clautolisp.xml").stat().st_size > 0)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_direct_suite_seule(self):
        sortie = self.run_ok("test-suite", "SUITE=foo/b", "VIA=direct")
        self.assertIn("OK    [foo-b] preludes-une-fois", sortie)
        self.assertIn("Total: 1  OK: 1", sortie)
        self.assertNotIn("[foo-a]", sortie)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_plat_et_hors_tests(self):
        sortie = self.run_ok("test-suite", "SUITE=test-unitaire-bornage src/test-unitaire-hors",
                             "VIA=direct")
        self.assertIn("==== DEMO ==== Total: 2  OK: 2  FAIL: 0", sortie)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_manifeste(self):
        self.assertIn("Total: 1  OK: 1  FAIL: 0", self.run_ok("test-man", "VIA=direct"))

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_only(self):
        sortie = self.run_ok("test-foo", "VIA=direct", "ONLY=foo-a/double,foo-lent")
        self.assertIn("==== DEMO ==== Total: 2  OK: 2", sortie)
        r = self.make("test-foo", "VIA=direct", "ONLY=rien")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("(ONLY)", r.stdout)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_echec_propage(self):
        r = self.make("test-rouge", "VIA=direct")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("FAIL", r.stdout)
        if ALFE:
            r = self.make("test-rouge")
            self.assertNotEqual(r.returncode, 0, r.stdout)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_ancien_point_entree(self):
        self.assertIn("Total: 1  OK: 1  FAIL: 0  ERROR: 0", self.run_ok("test-legacy", "VIA=direct"))
        # L'échec du prélude survit au rechargement du harnais par le manifeste.
        r = self.make("test-legacyko", "VIA=direct")
        self.assertNotEqual(r.returncode, 0, r.stdout)
        self.assertIn("absent-pour-le-test.lsp", r.stdout)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_manifeste_et_suite(self):
        sortie = self.run_ok("test-suite", "SUITE=src/test-legacy-extra legacy", "VIA=direct")
        self.assertIn("==== DEMO ==== Total: 2  OK: 2  FAIL: 0  ERROR: 0", sortie)

    def test_groupe_vide(self):
        r = self.make("test-vide", "VIA=direct")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("aucune suite", r.stderr)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_skip(self):
        sortie = self.run_ok("test-foo", "VIA=direct", "SKIP=foo-a/*")
        self.assertIn("==== DEMO ==== Total: 4  OK: 2  FAIL: 0  ERROR: 0  ABORT: 0  SKIP: 2", sortie)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_deux_groupes(self):
        sortie = self.run_ok("test-suite", "SUITE=foo/b test-unitaire-bornage", "VIA=direct")
        totaux = [l for l in sortie.splitlines() if l.startswith("==== DEMO ====")]
        self.assertEqual(len(totaux), 2, sortie)
        self.assertTrue(all("FAIL: 0  ERROR: 0" in t for t in totaux), totaux)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_crochets(self):
        self.assertIn("Total: 1  OK: 1", self.run_ok("test-crochet", "VIA=direct"))

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_scr_lanceur(self):
        sortie = self.run_ok("test-scr")
        self.assertIn("OK    [scr-a] un", sortie)
        self.assertIn("Total: 2  OK: 2  FAIL: 0  ERROR: 0", sortie)
        script = (self.projet / "tests/.autolisp-workdir/scr-clautolisp/tests.scr").read_text()
        self.assertIn('(C:RUN-NAMED "scr-a" "un")', script)
        self.assertIn("(C:WRITE-SUMMARY)", script)


if __name__ == "__main__":
    unittest.main(verbosity=2)
