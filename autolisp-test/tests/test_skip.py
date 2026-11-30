#!/usr/bin/env python3
"""Vérifie les tests omis (skip-test, AUTOLISP_TEST_SKIP) avec clautolisp.

Exécution : python3 autolisp-test/tests/test_skip.py
Le moteur clautolisp doit être disponible dans PATH (ou CLAUTOLISP_TEST_BIN).
Couvre le framework (run-suite), le harnais (C:MAIN) et le chemin natif
(C:RUN-NAMED, C:WRITE-SUMMARY) : sortie console, bilan, statut et JUnit.
"""

import os
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

RACINE = Path(__file__).resolve().parents[2]

SUITE = """(defsuite "h")
(in-suite "h")
(deftest "ok" (function (lambda () (is t nil))))
(deftest "manuel" (function (lambda () (skip-test "Controle visuel"))))
(deftest "apres-assertion"
  (function (lambda () (is t nil) (skip-test "Pas 3 manuel") (is nil "jamais"))))
(deftest "dans-signals"
  (function (lambda () (signals-error (function (lambda () (skip-test "imbrique"))) nil))))
(deftest "desactive" (function (lambda () (is nil "ne doit pas tourner"))))
(princ "")
"""

# Nom, issue et message attendus (le message n'est vérifié que pour SKIP).
ATTENDU = {
    "ok": ("OK", None),
    "manuel": ("SKIP", "Controle visuel"),
    "apres-assertion": ("SKIP", "Pas 3 manuel"),
    "dans-signals": ("SKIP", "imbrique"),
    "desactive": ("SKIP", "disabled by AUTOLISP_TEST_SKIP"),
}


def chemin_moteur(path):
    if sys.platform.startswith(("msys", "cygwin")):
        return subprocess.check_output(["cygpath", "-am", str(path)], text=True).strip()
    return Path(path).as_posix()


def moteur():
    return os.environ.get("CLAUTOLISP_TEST_BIN") or shutil.which("clautolisp") or "clautolisp"


def lancer(args, env):
    commande = [moteur(), "-norc", "--host", "cador", "--dialect", "bricscad-v26", *args]
    return subprocess.run(commande, capture_output=True, text=True, env={**os.environ, **env})


def cas_junit(rapport):
    racine = ET.parse(rapport).getroot()
    cas = {}
    for c in racine.iter("testcase"):
        omis = c.find("skipped")
        echec = c.find("failure")
        erreur = c.find("error")
        if omis is not None:
            cas[c.get("name")] = ("SKIP", omis.get("message"))
        elif echec is not None:
            cas[c.get("name")] = ("FAIL", None)
        elif erreur is not None:
            cas[c.get("name")] = ("ERROR", None)
        else:
            cas[c.get("name")] = ("OK", None)
    return racine, cas


def lignes(sortie):
    resultats = {}
    for ligne in sortie.splitlines():
        for issue in ("OK", "SKIP", "FAIL", "ERROR", "ABORT"):
            prefixe = issue + " "
            if ligne.startswith(prefixe) and "[h] " in ligne:
                reste = ligne.split("[h] ", 1)[1]
                nom, _, message = reste.partition(" -- ")
                resultats[nom.strip()] = (issue, message or None)
    return resultats


def verifier(nom, resultats, cas, racine):
    for test, (issue, message) in ATTENDU.items():
        assert resultats[test][0] == issue, (nom, test, resultats)
        if issue == "SKIP":
            assert resultats[test][1] == message, (nom, test, resultats)
        assert cas[test] == (issue, message), (nom, test, cas)
    assert racine.get("skipped") == "4" and racine.get("failures") == "0", (nom, racine.attrib)
    print(nom, "OK")


def framework(t):
    rapport = Path(t) / "framework.xml"
    r = lancer(
        [
            "-l", chemin_moteur(RACINE / "autolisp-test/test-framework.lsp"),
            "-l", chemin_moteur(Path(t) / "suite.lsp"),
            "-x", '(princ (strcat "\\nBILAN " (vl-princ-to-string (run-suite "h"))))',
            "-x", "(quit)",
        ],
        {"AUTOLISP_TEST_SKIP": "h/desactive", "AUTOLISP_TEST_JUNIT": chemin_moteur(rapport)},
    )
    assert "Total: 5  OK: 1  FAIL: 0  ERROR: 0  SKIP: 4" in r.stdout, r.stdout + r.stderr
    racine, cas = cas_junit(rapport)
    verifier("framework-run-suite", lignes(r.stdout), cas, racine)


def harnais(t):
    rapport = Path(t) / "main.xml"
    statut = Path(t) / "main.status"
    r = lancer(
        [
            "-x", f'(setq *tu:repo-dir* "{chemin_moteur(t)}" '
            f'*outils-autolisp-root* "{chemin_moteur(RACINE)}")',
            "-l", chemin_moteur(RACINE / "autolisp-test/test-runner.lsp"),
            "-x", '(tu:load-test "suite.lsp")',
            "-x", "(C:MAIN)",
            "-x", "(quit)",
        ],
        {
            "AUTOLISP_TEST_SKIP": "h/desactive",
            "AUTOLISP_TEST_JUNIT": chemin_moteur(rapport),
            "STATUSFILE": chemin_moteur(statut),
        },
    )
    assert "Total: 5  OK: 1  FAIL: 0  ERROR: 0  ABORT: 0  SKIP: 4" in r.stdout, r.stdout
    # Des omissions seules ne rendent pas le statut non nul.
    assert statut.read_text().strip() == "0", statut.read_text()
    racine, cas = cas_junit(rapport)
    verifier("harnais-c-main", lignes(r.stdout), cas, racine)


def natif(t):
    """C:RUN-NAMED : sous clautolisp, QUIT termine le processus au lieu
    d'appeler *error* ; l'interruption skip est donc simulée comme dans
    test_native_junit.py, et la désactivation par l'environnement est réelle."""
    rapport = Path(t) / "natif.xml"
    statut = Path(t) / "natif.status"
    r = lancer(
        [
            "-x", f'(setq *tu:repo-dir* "{chemin_moteur(t)}" '
            f'*outils-autolisp-root* "{chemin_moteur(RACINE)}")',
            "-l", chemin_moteur(RACINE / "autolisp-test/test-runner.lsp"),
            "-x", '(tu:load-test "suite.lsp")',
            "-x", '(C:RUN-NAMED "h" "ok")',
            "-x", '(C:RUN-NAMED "h" "desactive")',
            "-x", '(progn (setq *tu:junit-start* (t:millisecs) *tu:current-suite* "h" '
            '*tu:current-test* "manuel" *tu:total-count* (1+ *tu:total-count*) '
            "*t:throw-tag* 'skip *t:throw-value* \"Controle visuel\") "
            '(tu:trap-error "quit / exit abort"))',
            "-x", "(C:WRITE-SUMMARY)",
            "-x", "(quit)",
        ],
        {
            "AUTOLISP_TEST_SKIP": "h/desactive",
            "AUTOLISP_TEST_JUNIT": chemin_moteur(rapport),
            "STATUSFILE": chemin_moteur(statut),
        },
    )
    resultats = lignes(r.stdout)
    assert resultats["ok"] == ("OK", None), r.stdout
    assert resultats["desactive"] == ("SKIP", "disabled by AUTOLISP_TEST_SKIP"), r.stdout
    assert resultats["manuel"] == ("SKIP", "Controle visuel"), r.stdout
    assert "Total: 3  OK: 1  FAIL: 0  ERROR: 0  ABORT: 0  SKIP: 2" in r.stdout, r.stdout
    assert statut.read_text().strip() == "0", statut.read_text()
    racine, cas = cas_junit(rapport)
    assert cas == {
        "ok": ("OK", None),
        "desactive": ("SKIP", "disabled by AUTOLISP_TEST_SKIP"),
        "manuel": ("SKIP", "Controle visuel"),
    }, cas
    assert racine.get("skipped") == "2", racine.attrib
    print("natif-run-named OK")


def sans_variable(t):
    """Sans AUTOLISP_TEST_SKIP, le test désactivé tourne et échoue."""
    r = lancer(
        [
            "-l", chemin_moteur(RACINE / "autolisp-test/test-framework.lsp"),
            "-l", chemin_moteur(Path(t) / "suite.lsp"),
            "-x", '(run-suite "h")',
            "-x", "(quit)",
        ],
        {"AUTOLISP_TEST_SKIP": ""},
    )
    assert lignes(r.stdout + r.stderr)["desactive"][0] == "FAIL", r.stdout + r.stderr
    print("sans-variable OK")


with tempfile.TemporaryDirectory() as dossier:
    dossier = Path(dossier).resolve()
    (dossier / "suite.lsp").write_text(SUITE.replace("\n", "\r\n"), encoding="ascii")
    framework(dossier)
    harnais(dossier)
    natif(dossier)
    sans_variable(dossier)
