#!/usr/bin/env bash
# Copie un ensemble de release collecté dans la zone de téléchargement de
# poseidon, depuis la CI (job collect:release) ou à la main.
#
#   bash scripts/mirror-release-to-poseidon.sh <version> <dir>
#
# Même mécanique que clautolisp (scripts/mirror-release-to-poseidon.sh et
# documentation/poseidon-deploy.md de clautolisp) : <dir>, le dist/combined
# de collect:release, est publié sous
#   https://poseidon.informatimago.com/ogamita/outils-autolisp/releases/<version>/
# Les pages GitLab Release renvoient vers ces fichiers, durables, plutôt
# que vers des artefacts de job qui expirent.
#
# L'envoi se fait sous le compte release-ogamita de poseidon, propriétaire
# de l'arborescence web ogamita : chaque clé y est une commande forcée
# rrsync enfermée dans /var/www/poseidon/public_html/ogamita (rsync et
# rien d'autre, pas de shell). Les chemins distants sont donc relatifs à
# cette racine (outils-autolisp/releases/...), et les pages d'index sont
# générées ICI. Archives en lecture seule (444), répertoires en 755.
#
# Environnement : DEPLOY_SSH_PRIVATE_KEY et DEPLOY_KNOWN_HOSTS, en base64,
#   valeur ou variable CI de type File (variables protégées : présentes
#   seulement sur une ref protégée, donc sur un tag release-* protégé) ;
#   ou RELEASE_DEPLOY_KEY_FILE, fichier de clé privée en clair (envoi à la
#   main) ; DEPLOY_HOST (poseidon.informatimago.com), DEPLOY_USER
#   (release-ogamita).
set -euo pipefail
VER="${1:?usage: $0 <version> <dir>}"
DIR="${2:?usage: $0 <version> <dir>}"
HOST="${DEPLOY_HOST:-poseidon.informatimago.com}"
USER_="${DEPLOY_USER:-release-ogamita}"
PROJECT=outils-autolisp
BASE="$PROJECT/releases"
URL="https://poseidon.informatimago.com/ogamita/$BASE/$VER/"
GEN="$(cd "$(dirname "$0")" && pwd)/gen-release-index.py"

[ -d "$DIR" ] || { echo "pas de répertoire $DIR" >&2; exit 1; }
for f in manifest-release-assets.txt SHA256SUMS; do
    [ -f "$DIR/$f" ] || { echo "pas de $f dans $DIR" >&2; exit 1; }
done
# On ne publie pas un ensemble dont une archive ne correspond pas à sa somme.
if command -v sha256sum >/dev/null 2>&1; then
    ( cd "$DIR" && sha256sum -c --quiet SHA256SUMS )
else
    ( cd "$DIR" && shasum -a 256 -c --quiet SHA256SUMS )
fi

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
decode() {  # $1 : valeur d'une variable -- chemin (type File) ou texte base64
    if [ -f "$1" ]; then base64 -d "$1"; else printf '%s' "$1" | base64 -d; fi
}
if [ -n "${RELEASE_DEPLOY_KEY_FILE:-}" ]; then
    cp "$RELEASE_DEPLOY_KEY_FILE" "$work/id"
else
    [ -n "${DEPLOY_SSH_PRIVATE_KEY:-}" ] || {
        echo "DEPLOY_SSH_PRIVATE_KEY n'est pas définie (variable CI protégée :" >&2
        echo "le job doit tourner sur une ref protégée -- un tag release-*)" >&2
        exit 1; }
    decode "$DEPLOY_SSH_PRIVATE_KEY" > "$work/id"
fi
chmod 600 "$work/id"
if [ -n "${DEPLOY_KNOWN_HOSTS:-}" ]; then
    decode "$DEPLOY_KNOWN_HOSTS" > "$work/known_hosts"
    hostcheck="-o StrictHostKeyChecking=yes"
else
    : > "$work/known_hosts"
    hostcheck="-o StrictHostKeyChecking=accept-new"
fi
SSH="ssh -i $work/id -o IdentitiesOnly=yes -o BatchMode=yes $hostcheck -o UserKnownHostsFile=$work/known_hosts"

echo "== page de la release $VER"
python3 "$GEN" --version "$DIR" "$VER"

echo "== copie $DIR -> $USER_@$HOST:$BASE/$VER/"
ls -l "$DIR"
# rsync ne crée qu'un niveau de répertoire : on crée d'abord
# outils-autolisp/releases/ (vide) pour la toute première release.
mkdir -p "$work/empty/releases"
rsync -rlptz --chmod=D755 -e "$SSH" "$work/empty/" "$USER_@$HOST:$PROJECT/"
rsync -rlptz --delete --chmod=D755,F444 -e "$SSH" "$DIR/" "$USER_@$HOST:$BASE/$VER/"

echo "== index des releases et page du projet"
# Une version est un répertoire dont le nom commence par un chiffre.
versions=$(rsync --list-only -e "$SSH" "$USER_@$HOST:$BASE/" \
               | awk '$1 ~ /^d/ { n=$NF; if (n ~ /^[0-9]/) print n }')
# Découpage en mots voulu : $versions est une liste de noms sans espace.
# shellcheck disable=SC2086,SC2116
line=$(echo $versions)
echo "releases sur le serveur : $line"
case " $line " in
    *" $VER "*) ;;
    *) echo "la release $VER copiée n'est pas listée" >&2; exit 1 ;;
esac
# shellcheck disable=SC2086
python3 "$GEN" --root-index "$work/index.html" $versions
rsync -rlptz --chmod=F644 -e "$SSH" "$work/index.html" "$USER_@$HOST:$BASE/"
python3 "$GEN" --project-index "$work/project.html"
rsync -rlptz --chmod=F644 -e "$SSH" "$work/project.html" "$USER_@$HOST:$PROJECT/index.html"

echo "copié -> $URL"
