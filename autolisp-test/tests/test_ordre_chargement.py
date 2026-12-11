#!/usr/bin/env python3
"""Non-régression : ordre de chargement des fichiers de tests désignés par motif.

Exécution : python3 autolisp-test/tests/test_ordre_chargement.py

Spécification vérifiée : quand des fichiers sont désignés par un motif ou
par un répertoire, ils sont chargés dans l'ordre lexicographique de leurs
chemins, comparés octet par octet (ordre des codes de caractères, comme
LC_ALL=C), indépendamment de la locale et de l'ordre rendu par le système
de fichiers. Ainsi « 10 » précède « 9 », les majuscules précèdent « _ », qui
précède les minuscules.

Le système de fichiers énumère les répertoires dans un ordre quelconque, qui
peut changer d'une énumération à l'autre ; l'ordre stable vient d'un tri
explicite : tu:glob (tu:sort-strings) côté Lisp, LC_ALL=C sort côté pilote.
Un projet qui a besoin d'un autre ordre charge ses fichiers de tests
explicitement, un par un, dans un fichier de chargement.

Chemins couverts : groupe à plat (tests/test-<g>-*.lsp), groupe en
répertoire (tests/<g>/), motif de SUITE=, et tu:load-all dans un fichier de
chargement. Pour chacun : la sélection affichée par test-list et l'ordre
réel de chargement, tracé par chaque fichier au moment où il est chargé.
"""

import os
import re
import shutil
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

RACINE = Path(__file__).resolve().parents[2]
MK = RACINE / "autolisp-test" / "autolisp-test.mk"
CLAUTOLISP = os.environ.get("CLAUTOLISP_TEST_BIN") or shutil.which("clautolisp")
MAKE = shutil.which("make") or "make"
BASH = "/bin/bash" if Path("/bin/bash").exists() else (shutil.which("bash") or "bash")

# Noms choisis pour que l'ordre des octets diffère de l'ordre naturel et de
# celui d'une locale usuelle (fr_FR, en_US : a, B, Z ; 9 avant 10).
NOMS = ["a", "Z", "9", "_x", "B", "10"]
ORDRE_C = sorted(NOMS, key=lambda n: n.encode("utf-8"))  # 10 9 B Z _x a
assert ORDRE_C == ["10", "9", "B", "Z", "_x", "a"]


def suite(nom):
    # Chaque fichier trace son chargement : l'ordre des lignes CHARGE dans la
    # sortie est l'ordre de chargement.
    return (f'(t:emit-out "CHARGE {nom}")\n'
            f'(defsuite "s-{nom}")\n(in-suite "s-{nom}")\n'
            '(deftest "t" (function (lambda () (is t "ok"))))\n')


class OrdreChargement(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="autolisp-ordre-")
        cls.projet = Path(cls.tmp.name).resolve() / "ordre"
        fichiers = {}
        # L'ordre de création est volontairement différent de l'ordre attendu.
        for nom in reversed(NOMS):
            fichiers[f"tests/test-plat-{nom}.lsp"] = suite(f"plat-{nom}")
            fichiers[f"tests/rep/f-{nom}.lsp"] = suite(f"rep-{nom}")
            fichiers[f"autres/m-{nom}.lsp"] = suite(f"motif-{nom}")
        fichiers["tests/test-charge.lsp"] = '(tu:load-all "autres/m-*.lsp" \'(loader tu:load-test))\n'
        fichiers["Makefile"] = textwrap.dedent(f"""\
            AUTOLISP_TEST_GROUPS = plat rep charge
            AUTOLISP_TEST_PROJECT = ORDRE
            include {MK.as_posix()}
            """)
        for chemin, contenu in fichiers.items():
            f = cls.projet / chemin
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(contenu, encoding="utf-8")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def make(self, *args):
        commande = [MAKE, "-s", f"AUTOLISP_TEST_BASH={BASH}", "VIA=direct", *args]
        if CLAUTOLISP:
            commande.append(f"CLAUTOLISP={CLAUTOLISP}")
        # Une locale qui trie autrement que les octets ne doit rien changer.
        env = {**os.environ, "LC_ALL": "fr_FR.UTF-8", "LANG": "fr_FR.UTF-8"}
        return subprocess.run(commande, cwd=self.projet, capture_output=True, text=True, env=env)

    def liste(self, selecteur):
        r = self.make("test-list", f"SUITE={selecteur}")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return [l.split("\t")[2] for l in r.stdout.splitlines() if l.split("\t")[1:2] == ["suite"]]

    def executees(self, *args):
        r = self.make(*args)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return re.findall(r"^---- Suite \[s-[a-z]+-(.+)\] ----$", r.stdout, re.M)

    def chargees(self, *args):
        r = self.make(*args)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return [n.split("-", 1)[1] for n in re.findall(r"^CHARGE (\S+)$", r.stdout, re.M)]

    # --- Sélection résolue par le pilote ---------------------------------

    def test_liste_groupe_plat(self):
        self.assertEqual(self.liste("plat"), [f"tests/test-plat-{n}.lsp" for n in ORDRE_C])

    def test_liste_repertoire(self):
        self.assertEqual(self.liste("rep"), [f"tests/rep/f-{n}.lsp" for n in ORDRE_C])

    def test_liste_motif(self):
        self.assertEqual(self.liste("autres/m-*"), [f"autres/m-{n}.lsp" for n in ORDRE_C])

    # --- Ordre réel de chargement ----------------------------------------

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_chargement_groupe_plat(self):
        self.assertEqual(self.chargees("test-plat"), ORDRE_C)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_chargement_repertoire(self):
        self.assertEqual(self.chargees("test-rep"), ORDRE_C)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_chargement_tu_load_all(self):
        # tu:load-all charge par motif côté Lisp (tu:glob).
        self.assertEqual(self.chargees("test-charge"), ORDRE_C)


class OrdreExecution(OrdreChargement):
    """run-all exécute les suites dans l'ordre de leur chargement."""

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_execution_groupe_plat(self):
        self.assertEqual(self.executees("test-plat"), ORDRE_C)

    @unittest.skipUnless(CLAUTOLISP, "clautolisp absent")
    def test_execution_tu_load_all(self):
        self.assertEqual(self.executees("test-charge"), ORDRE_C)


if __name__ == "__main__":
    unittest.main(verbosity=2)
