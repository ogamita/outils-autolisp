#!/bin/bash
# Construit les programmes de la lane Windows x86-64 (job CI
# release:programs:windows:x86-64), sous le bash de MSYS2.
#
# Le job tourne sur un runner shell dont l'exécuteur est PowerShell.
# Écrire ces commandes en ligne, dans un `bash -lc "..."', obligeait à
# imbriquer des guillemets : PowerShell ne reconnaît pas `\"' comme
# échappement, et la commande arrivait coupée à bash. Ici, plus aucune
# citation ne traverse PowerShell.
#
# Variables attendues dans l'environnement (celles du job) :
#   CLAUTOLISP_REF      branche ou tag de clautolisp à construire
#   CLAUTOLISP_GIT_URL  dépôt de clautolisp
#   CLAUTOLISP_PREFIX   où déballer les bibliothèques clautolisp
set -eu
cd "$(dirname "$0")/.."

: "${CLAUTOLISP_REF:?}" "${CLAUTOLISP_GIT_URL:?}" "${CLAUTOLISP_PREFIX:?}"

# Le runner fournit des chemins Windows (C:\...) : on les passe en
# chemins MSYS pour bash, make et tar.
if command -v cygpath >/dev/null 2>&1; then
    CLAUTOLISP_PREFIX=$(cygpath -u "$CLAUTOLISP_PREFIX")
fi
export CLAUTOLISP_PREFIX

for t in sbcl make git cmake unzip; do
    printf '  %s: %s\n' "$t" "$(command -v "$t" || echo ABSENT)"
done

rm -rf clautolisp-src
git clone --depth 1 --branch "$CLAUTOLISP_REF" "$CLAUTOLISP_GIT_URL" clautolisp-src
git -C clautolisp-src submodule update --init --recursive --depth 1
make -C clautolisp-src release-libraries

# Sous Windows, clautolisp publie ses bibliothèques en .zip ; ailleurs
# en .tar.bz2. On accepte les deux formes.
mkdir -p "$CLAUTOLISP_PREFIX"
found=0
for t in clautolisp-src/dist/clautolisp-*-libraries-*.zip \
         clautolisp-src/dist/clautolisp-*-libraries-*.tar.bz2; do
    [ -f "$t" ] || continue
    found=1
    echo "déballage : $t"
    case "$t" in
        *.zip)     unzip -q -o "$t" -d "$CLAUTOLISP_PREFIX" ;;
        *.tar.bz2) tar -C "$CLAUTOLISP_PREFIX" -xjf "$t" ;;
    esac
done
if [ "$found" = 0 ]; then
    echo "FAIL: aucune archive de bibliothèques dans clautolisp-src/dist/" >&2
    ls -l clautolisp-src/dist/ >&2 || true
    exit 1
fi
test -f "$CLAUTOLISP_PREFIX/share/common-lisp/source/clautolisp/clautolisp.asd"

make build-programs CLAUTOLISP_PREFIX="$CLAUTOLISP_PREFIX"
make release-programs CLAUTOLISP_PREFIX="$CLAUTOLISP_PREFIX"
ls -l dist/
