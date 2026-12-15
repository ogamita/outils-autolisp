#!/usr/bin/env python3
"""Octets du journal et des résultats de la sonde (contrat d'interface).

Lance clautolisp sur la sonde, dans un répertoire de travail temporaire,
puis vérifie au niveau des octets ce que lisent validation.ahk et le
surveillant : UTF-8 sans BOM, fins de ligne LF, champs séparés par des
tabulations, première ligne OK/ECHEC des résultats, aucun fichier
temporaire restant.

Variables : CLAUTOLISP (défaut clautolisp), CLAUTOLISP_DIALECT (défaut
bricscad).
"""

import os
import re
import subprocess
import sys
import tempfile

ICI = os.path.dirname(os.path.abspath(__file__))
PROJET = os.path.dirname(ICI)
SONDE = os.path.join(PROJET, "src", "autolisp-validation.lsp")
with open(os.path.join(os.path.dirname(PROJET), "VERSION"), encoding="utf-8") as f:
    VERSION = f.read().strip()

ECHECS = []


def verifier(condition, message):
    if condition:
        print("OK    " + message)
    else:
        print("FAIL  " + message)
        ECHECS.append(message)


def lisp_chaine(texte):
    return '"' + texte.replace("\\", "\\\\").replace('"', '\\"') + '"'


def lancer(travail):
    formes = [
        "(tv:installer %s)" % lisp_chaine(travail),
        '(tv:journaliser "MARQUE" "chemin/é\\tà")',
        "(tv:repondre 1 '(list \"é\" 1.5 (list 2 3)))",
        "(tv:repondre 2 '(tv--erreur \"échec é\"))",
        "(tv:desinstaller)",
    ]
    commande = [os.environ.get("CLAUTOLISP", "clautolisp"), "-norc",
                "--dialect", os.environ.get("CLAUTOLISP_DIALECT", "bricscad"),
                "-q", "-l", SONDE]
    for forme in formes:
        commande += ["-x", forme]
    commande += ["-x", "(quit)"]
    resultat = subprocess.run(commande, capture_output=True, timeout=120)
    if resultat.returncode != 0:
        sys.stderr.write(resultat.stdout.decode("utf-8", "replace"))
        sys.stderr.write(resultat.stderr.decode("utf-8", "replace"))
    verifier(resultat.returncode == 0, "clautolisp termine sans erreur")


def lire(chemin):
    with open(chemin, "rb") as f:
        return f.read()


def verifier_texte(nom, octets):
    verifier(not octets.startswith(b"\xef\xbb\xbf"), nom + " : pas de BOM")
    verifier(b"\r" not in octets, nom + " : fins de ligne LF, sans CR")
    verifier(octets.endswith(b"\n"), nom + " : dernière ligne terminée par LF")
    try:
        texte = octets.decode("utf-8")
    except UnicodeDecodeError:
        verifier(False, nom + " : UTF-8 valide")
        return ""
    verifier(True, nom + " : UTF-8 valide")
    return texte


def main():
    with tempfile.TemporaryDirectory() as racine:
        travail = os.path.join(racine, "cas")
        lancer(travail)
        sonde = os.path.join(travail, "sonde")

        journal = os.path.join(sonde, "journal.txt")
        verifier(os.path.isfile(journal), "journal.txt écrit")
        if os.path.isfile(journal):
            texte = verifier_texte("journal.txt", lire(journal))
            lignes = texte.split("\n")[:-1]
            motif = re.compile(r"^\d+\t[A-Z-]+\t[^\t]*$")
            verifier(all(motif.match(l) for l in lignes),
                     "journal.txt : horodatage<TAB>TYPE<TAB>champ")
            verifier(len(lignes) == 2, "journal.txt : deux événements")
            if len(lignes) == 2:
                verifier(lignes[0].split("\t")[1:] == ["SONDE-PRETE", VERSION],
                         "journal.txt : SONDE-PRETE version")
                verifier(lignes[1].split("\t")[1:] == ["MARQUE", "chemin/é à"],
                         "journal.txt : champ accentué, tabulation remplacée")
                verifier(int(lignes[0].split("\t")[0]) > 1.7e12,
                         "journal.txt : millisecondes depuis 1970")

        resultats = os.path.join(sonde, "resultats")
        r1 = os.path.join(resultats, "1.txt")
        r2 = os.path.join(resultats, "2.txt")
        verifier(os.path.isfile(r1) and os.path.isfile(r2), "resultats/1.txt et 2.txt écrits")
        if os.path.isfile(r1):
            texte = verifier_texte("1.txt", lire(r1))
            verifier(texte == 'OK\n("é" 1.5 (2 3))\n', "1.txt : OK puis la valeur")
        if os.path.isfile(r2):
            texte = verifier_texte("2.txt", lire(r2))
            lignes = texte.split("\n")
            verifier(lignes[0] == "ECHEC" and "échec é" in lignes[1],
                     "2.txt : ECHEC puis le message")
        if os.path.isdir(resultats):
            verifier(sorted(os.listdir(resultats)) == ["1.txt", "2.txt"],
                     "resultats/ : aucun fichier temporaire restant")

    print("---- %s ----" % ("ECHEC" if ECHECS else "REUSSI"))
    return 1 if ECHECS else 0


if __name__ == "__main__":
    sys.exit(main())
