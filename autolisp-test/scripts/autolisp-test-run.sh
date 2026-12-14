#!/usr/bin/env bash
# autolisp-test-run.sh -- Pilote des points d'entrée de tests autolisp-test.
#
# Appelé par les cibles de autolisp-test.mk ; utilisable directement.
#
# Usage (les options peuvent précéder ou suivre la commande) :
#   autolisp-test-run.sh list   [options] SÉLECTEUR...
#   autolisp-test-run.sh run    [options] SÉLECTEUR...
#   autolisp-test-run.sh groups [options]
#   autolisp-test-run.sh place  [options] GROUPE NOM
#   autolisp-test-run.sh sources [options] SÉLECTEUR...
#
# list affiche la sélection résolue sans l'exécuter ; place dit où écrire une
# nouvelle suite NOM du groupe GROUPE et ce qu'il faut modifier pour qu'elle
# soit chargée ; sources charge seulement les préludes de la sélection, sous
# clautolisp, et affiche les fichiers qu'ils ont chargés (voir plus bas).
#
# Un SÉLECTEUR désigne, dans cet ordre de priorité :
#   - un groupe déclaré (--group) : tout le groupe ;
#   - un répertoire tests/S/ : toutes ses suites, récursivement ;
#   - un fichier tests/S.lsp, puis S.lsp relatif à la racine du dépôt ;
#   - un motif (* ? [...]) développé sous tests/, sinon sous la racine.
# Les fichiers et répertoires dont le nom commence par « _ » ne sont jamais
# des suites. Le groupe d'un fichier à plat test-G-X.lsp est le plus long
# groupe déclaré G ; tests/test-G.lsp est le manifeste du groupe G. Un groupe
# déclaré avec --group-suites a exactement les suites que désignent ses
# sélecteurs (relatifs au dépôt, motifs admis), par exemple des fichiers de
# tests rangés à côté des sources ; un fichier désigné ainsi appartient à ce
# groupe.
#
# ONLY sur plusieurs groupes : chaque groupe tolère de ne rien retenir, mais
# l'ensemble doit retenir au moins un test.
#
# Options :
#   --repo DIR              racine du projet (défaut : répertoire courant)
#   --tests-dir DIR         racine des sélecteurs, relative au dépôt (tests)
#   --project NOM           libellé du bilan et nom des rapports JUnit
#   --group G CAO MODE OPTS groupe déclaré, avec son moteur effectif, son mode
#                           (alfe, direct, scr ou lanceur de crochet) et les
#                           options du moteur (mots séparés par des espaces)
#   --group-suites G SÉLS   suites du groupe G (sélecteurs séparés par des
#                           espaces, relatifs au dépôt, .lsp facultatif)
#   --default CAO MODE OPTS moteur des groupes non déclarés
#   --encoding ENC          encodage des sources (-Esource)
#   --dwt FICHIER           gabarit copié dans le workdir et ouvert (--dwg)
#   --hook FICHIER          crochet bash, répétable
#   --junit-dir DIR         écrit DIR/<projet>-<groupe>-<cao>.xml
#   --workdir-root DIR      racine des workdirs (tests/.autolisp-workdir)
#   --timeout SECONDES      délai des modes scr et lanceurs (600)
#   --scr-command CMD       commande CAO du mode scr ; {dwg}, {script} et
#                           {workdir} y sont remplacés
#   --only MOTIF            AUTOLISP_TEST_ONLY
#   --skip MOTIF            AUTOLISP_TEST_SKIP
#   --case-insensitive      CLAUTOLISPCASEINSENSITIVEPATHS=1
#   --sources-options OPTS  options de clautolisp pour la commande sources
#                           quand le moteur du groupe n'est pas clautolisp
#                           (défaut : --host nihil)
#   --clautolisp BIN, --alfe BIN
#
# Crochets : chaque fichier --hook est sourcé une fois ; il dispose de
#   tu_on prepare|check FONCTION   appelée pour chaque groupe ;
#   tu_add_lisp -l FICHIER | -x FORME  avant le chargement du harnais ;
#   tu_add_finish -x FORME         après (C:MAIN) ;
#   tu_launcher NOM FONCTION       mode VIA=NOM ; la fonction reçoit le
#                                  dessin, le script .scr, le workdir et le
#                                  délai (mode expérimental, comme scr) ;
# et des variables TU_GROUP, TU_CAD, TU_VIA, TU_WORKDIR, TU_REPO, TU_JUNIT,
# TU_PROJECT, TU_OUTILS_ROOT, TU_DWG (modifiable dans prepare).
#
# Code de sortie : 0 seulement si chaque groupe a écrit le statut 0, que son
# moteur s'est terminé normalement et que le rapport JUnit demandé existe.

set -o pipefail

tu_die() { printf 'autolisp-test-run: %s\n' "$*" >&2; exit 2; }
tu_warn() { printf 'autolisp-test-run: %s\n' "$*" >&2; }

# --- Emplacements ------------------------------------------------------------

TU_SELF_DIR=$(cd "$(dirname "$0")" && pwd -P) || tu_die "répertoire du pilote introuvable"
TU_AT_DIR=$(dirname "$TU_SELF_DIR")
TU_OUTILS_ROOT=$(dirname "$TU_AT_DIR")
[ -f "$TU_AT_DIR/test-runner.lsp" ] && [ -f "$TU_AT_DIR/run-tests.lsp" ] \
    || tu_die "test-runner.lsp ou run-tests.lsp absent de $TU_AT_DIR"

# Chemin pour le moteur : forme C:/... sous MSYS2, inchangé ailleurs.
tu_native() {
    if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi
}

# Littéral de chaîne AutoLISP.
tu_lisp_str() {
    local s=$1
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    printf '"%s"' "$s"
}

# --- Arguments ---------------------------------------------------------------

command=
TU_REPO=$PWD
TESTS_DIR=tests
TU_PROJECT=
ENCODING=
DWT=
JUNIT_DIR=
WORKDIR_ROOT=
TIMEOUT=600
SCR_COMMAND=
ONLY=
SKIP=
CASE_INSENSITIVE=
CLAUTOLISP_BIN=${CLAUTOLISP:-clautolisp}
ALFE_BIN=${ALFE:-alfe}
HOOK_FILES=()
SELECTORS=()
# Groupes déclarés : tableaux parallèles (bash 3.2 n'a pas de tableaux associatifs).
G_NAMES=()
G_CADS=()
G_VIAS=()
G_OPTS=()
GS_NAMES=()
GS_SELS=()
DEF_CAD=clautolisp
DEF_VIA=alfe
DEF_OPTS=
SOURCES_OPTS="--host nihil"

while [ $# -gt 0 ]; do
    case $1 in
        --repo) TU_REPO=$2; shift 2 ;;
        --tests-dir) TESTS_DIR=$2; shift 2 ;;
        --project) TU_PROJECT=$2; shift 2 ;;
        --group)
            [ $# -ge 5 ] || tu_die "--group attend G CAO MODE OPTIONS"
            G_NAMES+=("$2"); G_CADS+=("$3"); G_VIAS+=("$4"); G_OPTS+=("$5"); shift 5 ;;
        --group-suites)
            [ $# -ge 3 ] || tu_die "--group-suites attend G SÉLECTEURS"
            GS_NAMES+=("$2"); GS_SELS+=("$3"); shift 3 ;;
        --default)
            [ $# -ge 4 ] || tu_die "--default attend CAO MODE OPTIONS"
            DEF_CAD=$2; DEF_VIA=$3; DEF_OPTS=$4; shift 4 ;;
        --encoding) ENCODING=$2; shift 2 ;;
        --dwt) DWT=$2; shift 2 ;;
        --hook) HOOK_FILES+=("$2"); shift 2 ;;
        --junit-dir) JUNIT_DIR=$2; shift 2 ;;
        --workdir-root) WORKDIR_ROOT=$2; shift 2 ;;
        --timeout) TIMEOUT=$2; shift 2 ;;
        --scr-command) SCR_COMMAND=$2; shift 2 ;;
        --only) ONLY=$2; shift 2 ;;
        --skip) SKIP=$2; shift 2 ;;
        --case-insensitive) CASE_INSENSITIVE=1; shift ;;
        --sources-options) SOURCES_OPTS=$2; shift 2 ;;
        --clautolisp) CLAUTOLISP_BIN=$2; shift 2 ;;
        --alfe) ALFE_BIN=$2; shift 2 ;;
        --) shift; while [ $# -gt 0 ]; do SELECTORS+=("$1"); shift; done ;;
        -*) tu_die "option inconnue : $1" ;;
        *)
            # Le premier mot qui n'est pas une option est la commande.
            if [ -z "$command" ]; then command=$1; else SELECTORS+=("$1"); fi
            shift ;;
    esac
done
case $command in
    list|run|groups|place|sources) ;;
    '') tu_die "commande manquante (list, run, groups, place, sources)" ;;
    *) tu_die "commande inconnue : $command" ;;
esac

TU_REPO=$(cd "$TU_REPO" 2>/dev/null && pwd -P) || tu_die "dépôt introuvable : $TU_REPO"
TESTS_DIR=${TESTS_DIR%/}
TESTS=$TU_REPO/$TESTS_DIR
[ -n "$TU_PROJECT" ] || TU_PROJECT=$(basename "$TU_REPO")
[ -n "$WORKDIR_ROOT" ] || WORKDIR_ROOT=$TESTS/.autolisp-workdir

# --- Groupes -----------------------------------------------------------------

tu_group_index() {
    local i=0
    while [ $i -lt ${#G_NAMES[@]} ]; do
        if [ "${G_NAMES[$i]}" = "$1" ]; then printf '%s' $i; return 0; fi
        i=$((i + 1))
    done
    return 1
}

# Sélecteurs --group-suites d'un groupe, ou échec s'il n'en a pas.
tu_group_suites() {
    local i=0
    while [ $i -lt ${#GS_NAMES[@]} ]; do
        if [ "${GS_NAMES[$i]}" = "$1" ]; then printf '%s' "${GS_SELS[$i]}"; return 0; fi
        i=$((i + 1))
    done
    return 1
}

# Groupe --group-suites qui désigne un fichier (relatif au dépôt), ou échec.
tu_group_of_file() {
    local i=0 sel
    while [ $i -lt ${#GS_NAMES[@]} ]; do
        set -f
        for sel in ${GS_SELS[$i]}; do
            sel=${sel%.lsp}
            # shellcheck disable=SC2254
            case $1 in $sel.lsp) set +f; printf '%s' "${GS_NAMES[$i]}"; return 0 ;; esac
        done
        set +f
        i=$((i + 1))
    done
    return 1
}

# Groupe d'un fichier à plat (nom de base sans .lsp) : « G manifest » si le
# nom est test-G, « G suite » pour le plus long G tel que le nom commence par
# test-G-, rien sinon.
tu_flat_group() {
    local base=$1 g best=
    for g in ${G_NAMES[@]+"${G_NAMES[@]}"}; do
        if [ "$base" = "test-$g" ]; then printf '%s manifest' "$g"; return 0; fi
        case $base in
            "test-$g-"*) if [ ${#g} -gt ${#best} ]; then best=$g; fi ;;
        esac
    done
    [ -n "$best" ] && printf '%s suite' "$best"
    return 0
}

# --- Résolution des sélecteurs -----------------------------------------------
# Chaque suite résolue donne une ligne « groupe<TAB>type<TAB>chemin » (chemin
# relatif au dépôt) dans $RESOLVED. Le groupe « - » signifie : aucun groupe.

RESOLVED=
tu_add() { RESOLVED="$RESOLVED$1	$2	$3
"; }

# Suites d'un répertoire de tests/ (chemin relatif à tests/), récursivement,
# en ordre C, sans les fichiers ni répertoires préfixés par « _ » ou « . ».
# Un répertoire sans suite est une erreur.
tu_dir_suites() {
    local rel=$1 group=${1%%/*} f n=0
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        tu_add "$group" suite "$TESTS_DIR/$f"
        n=$((n + 1))
    done <<EOF
$(cd "$TESTS" && find "$rel" -type f -name '*.lsp' | sed 's|^\./||' | grep -Ev '(^|/)[_.]' | LC_ALL=C sort)
EOF
    [ $n -gt 0 ] || tu_die "aucune suite dans $TESTS_DIR/$rel/ (les noms en _ sont exclus)"
}

# Vrai si un composant du chemin commence par « _ » ou « . ».
tu_excluded() {
    case /$1 in */_*|*/.*) return 0 ;; esac
    return 1
}

# Fichier existant : chemin relatif au dépôt.
tu_file_suite() {
    local relrepo=$1 base kind group gk
    base=$(basename "$relrepo" .lsp)
    if group=$(tu_group_of_file "$relrepo"); then
        tu_add "$group" suite "$relrepo"; return
    fi
    case $relrepo in
        "$TESTS_DIR"/*/*)
            group=${relrepo#"$TESTS_DIR"/}; group=${group%%/*}
            tu_add "$group" suite "$relrepo"; return ;;
    esac
    gk=$(tu_flat_group "$base")
    if [ -n "$gk" ]; then
        group=${gk% *}; kind=${gk#* }
        tu_add "$group" "$kind" "$relrepo"
    else
        tu_warn "aucun groupe pour $relrepo : seul $TESTS_DIR/_prelude.lsp sera chargé"
        tu_add - suite "$relrepo"
    fi
}

tu_resolve_group() {
    local g=$1 f base gk found= sels sel m
    if sels=$(tu_group_suites "$g"); then
        set -f
        for sel in $sels; do
            sel=${sel%.lsp}
            set +f
            shopt -s nullglob
            for m in $(cd "$TU_REPO" && printf '%s\n' $sel.lsp | LC_ALL=C sort -u); do
                tu_excluded "$m" && continue
                [ -f "$TU_REPO/$m" ] || continue
                tu_add "$g" suite "$m"; found=1
            done
            shopt -u nullglob
            set -f
        done
        set +f
        [ -n "$found" ] || tu_die "groupe $g : aucun fichier pour ses suites ($sels)"
        return
    fi
    if [ -d "$TESTS/$g" ] && [ -f "$TESTS/test-$g.lsp" ]; then
        tu_die "groupe $g ambigu : $TESTS_DIR/$g/ et $TESTS_DIR/test-$g.lsp existent tous les deux"
    fi
    if [ -d "$TESTS/$g" ]; then
        tu_dir_suites "$g"; return
    fi
    if [ -f "$TESTS/test-$g.lsp" ]; then
        tu_add "$g" manifest "$TESTS_DIR/test-$g.lsp"; return
    fi
    # Ordre lexicographique des octets (LC_ALL=C), indépendant de la locale
    # et identique à celui de tu:glob côté Lisp.
    for f in $(cd "$TESTS" && printf '%s\n' test-"$g"-*.lsp | LC_ALL=C sort); do
        f=$TESTS/$f
        [ -f "$f" ] || continue
        base=$(basename "$f" .lsp)
        gk=$(tu_flat_group "$base")
        if [ "${gk% *}" = "$g" ]; then tu_add "$g" suite "$TESTS_DIR/$base.lsp"; found=1; fi
    done
    [ -n "$found" ] || tu_die "groupe $g : aucune suite ($TESTS_DIR/$g/, $TESTS_DIR/test-$g.lsp ou $TESTS_DIR/test-$g-*.lsp)"
}

tu_resolve_selector() {
    local s=${1%.lsp} m matched=
    if tu_group_index "$s" >/dev/null; then tu_resolve_group "$s"; return; fi
    case $s in
        *[\*\?\[]*)
            shopt -s nullglob
            for m in $(cd "$TESTS" && printf '%s\n' $s $s.lsp | LC_ALL=C sort -u); do
                tu_excluded "$m" && continue
                [ -d "$TESTS/$m" ] || [ "${m%.lsp}" != "$m" ] || continue
                matched=1
                if [ -d "$TESTS/$m" ]; then tu_dir_suites "$m"; else tu_file_suite "$TESTS_DIR/$m"; fi
            done
            if [ -z "$matched" ]; then
                for m in $(cd "$TU_REPO" && printf '%s\n' $s.lsp | LC_ALL=C sort -u); do
                    tu_excluded "$m" && continue
                    matched=1; tu_file_suite "$m"
                done
            fi
            shopt -u nullglob
            [ -n "$matched" ] || tu_die "aucun fichier ne correspond au sélecteur $1"
            return ;;
    esac
    if [ -d "$TESTS/$s" ]; then tu_dir_suites "$s"; return; fi
    if [ -f "$TESTS/$s.lsp" ]; then tu_file_suite "$TESTS_DIR/$s.lsp"; return; fi
    if [ -f "$TU_REPO/$s.lsp" ]; then tu_file_suite "$s.lsp"; return; fi
    tu_die "aucun fichier ne correspond au sélecteur $1"
}

# Prélude d'un groupe et, pour une suite rangée sous tests/G/, ceux des
# sous-répertoires jusqu'au sien. Écrit les chemins relatifs, dans l'ordre.
tu_preludes_for() {
    local group=$1 path=$2 dir rest part
    [ -f "$TESTS/_prelude.lsp" ] && printf '%s\n' "$TESTS_DIR/_prelude.lsp"
    [ "$group" = - ] && return 0
    if [ -d "$TESTS/$group" ]; then
        [ -f "$TESTS/$group/_prelude.lsp" ] && printf '%s\n' "$TESTS_DIR/$group/_prelude.lsp"
        case $path in
            "$TESTS_DIR/$group"/*)
                rest=${path#"$TESTS_DIR/$group"/}
                dir=$TESTS_DIR/$group
                while [ "${rest#*/}" != "$rest" ]; do
                    part=${rest%%/*}; rest=${rest#*/}
                    dir=$dir/$part
                    [ -f "$TU_REPO/$dir/_prelude.lsp" ] && printf '%s\n' "$dir/_prelude.lsp"
                done ;;
        esac
    elif [ -f "$TESTS/_prelude-$group.lsp" ]; then
        printf '%s\n' "$TESTS_DIR/_prelude-$group.lsp"
    fi
    return 0
}

# --- Commande place ----------------------------------------------------------
# place G NOM : où écrire une nouvelle suite NOM du groupe déclaré G, et ce
# qu'il faut modifier pour qu'elle soit chargée par « make test-G ». Lignes
# « G<TAB>type<TAB>... », dans cet ordre :
#   suite<TAB>CHEMIN               fichier de la suite, relatif au dépôt ;
#   prelude<TAB>CHEMIN             préludes chargés avant elle, dans l'ordre ;
#   declare<TAB>VARIABLE<TAB>SÉL   sélecteur à ajouter à la variable make
#                                  AUTOLISP_TEST_SUITES_<G> du projet ;
#   register<TAB>FICHIER<TAB>FORME forme à ajouter à un manifeste.
# La disposition du groupe se lit comme pour la résolution : --group-suites
# (suites nommées, par exemple à côté des sources), sinon tests/G/ (une suite
# par fichier du répertoire), sinon fichiers à plat tests/test-G-NOM.lsp,
# chargés par le manifeste tests/test-G.lsp s'il existe. Un manifeste d'un
# autre groupe qui charge nommément une suite de G (comme le groupe « tous »
# de test-gamma) doit aussi charger la nouvelle ; un manifeste dont un motif
# tu:load-all couvre déjà la nouvelle suite n'a rien à changer.
# Les manifestes sont lus comme du texte : seules les formes (tu:load-test
# "...") et (tu:load-all "..." ...) écrites telles quelles sont reconnues.

# Plus long préfixe commun des arguments.
tu_common_prefix() {
    local p=$1 s
    shift
    for s in "$@"; do
        while [ -n "$p" ]; do
            case $s in "$p"*) break ;; esac
            p=${p%?}
        done
    done
    printf '%s' "$p"
}

# Vrai si CHEMIN correspond au MOTIF comme pour tu:glob : composant par
# composant (un joker ne franchit pas « / »), casse ignorée.
tu_glob_match() {
    local pat=$1 path=$2 i=0 ok=0 IFS=/
    local -a pp qq
    set -f
    # shellcheck disable=SC2206
    pp=($pat)
    # shellcheck disable=SC2206
    qq=($path)
    set +f
    [ ${#pp[@]} -eq ${#qq[@]} ] || return 1
    shopt -s nocasematch
    while [ $i -lt ${#pp[@]} ]; do
        # shellcheck disable=SC2053
        [[ ${qq[$i]} == ${pp[$i]} ]] || { ok=1; break; }
        i=$((i + 1))
    done
    shopt -u nocasematch
    return $ok
}

# Chaînes passées à la FORME (tu:load-test ou tu:load-all) dans un fichier,
# commentaires « ; » retirés.
tu_forms_in() {
    sed 's/;.*//' "$2" | tr -d '\r' \
        | grep -oiE "\\($1[[:space:]]+\"[^\"]*\"" | sed -E 's/.*"([^"]*)"$/\1/'
}

# Vrai si un motif tu:load-all du manifeste couvre CHEMIN.
tu_manifest_covers() {
    local pat
    while IFS= read -r pat; do
        [ -n "$pat" ] || continue
        tu_glob_match "$pat" "$2" && return 0
    done <<EOF
$(tu_forms_in tu:load-all "$1")
EOF
    return 1
}

# Suites actuelles d'un groupe (chemins relatifs au dépôt), sans erreur
# pour un groupe encore vide.
tu_current_suites() {
    ( RESOLVED=; tu_resolve_group "$1" 2>/dev/null && printf '%s' "$RESOLVED" ) \
        | awk -F'\t' '$2 == "suite" {print $3}'
}

tu_place() {
    local g=$1 name=${2%.lsp} sels sel glob= first dir prefix path gk h m
    local listed current declare_var= declare_sel= registers=
    local -a bases=()
    tu_group_index "$g" >/dev/null || tu_die "place : groupe non déclaré : $g"
    case /$name/ in
        //|*/../*|*/./*|*/_*|*/.*|*[\*\?\[]*) tu_die "place : nom de suite invalide : $2" ;;
    esac
    case $name in /*|[A-Za-z]:*) tu_die "place : nom de suite invalide : $2" ;; esac
    if sels=$(tu_group_suites "$g"); then
        set -f
        for sel in $sels; do
            case $sel in *[\*\?\[]*) glob=${sel%.lsp}; break ;; esac
        done
        if [ -n "$glob" ]; then
            # Un motif couvre déjà la nouvelle suite : rien à déclarer.
            path=${glob/\*/$name}.lsp
            case $path in *[\*\?\[]*) set +f; tu_die "place : motif $glob du groupe $g trop complexe pour y placer $name" ;; esac
        else
            for sel in $sels; do bases+=("$(basename "${sel%.lsp}")"); done
            first=${sels%% *}; first=${first%.lsp}
            dir=$(dirname "$first")
            prefix=$(tu_common_prefix "${bases[@]}")
            # Le préfixe s'arrête au dernier « - » : test-objet et test-oiseau
            # donnent test-, pas test-o.
            case $prefix in *-*) prefix=${prefix%-*}- ;; *) prefix= ;; esac
            if [ "$dir" = . ]; then path=$prefix$name.lsp; else path=$dir/$prefix$name.lsp; fi
            declare_var=AUTOLISP_TEST_SUITES_$g
            declare_sel=${path%.lsp}
        fi
        set +f
    elif [ -d "$TESTS/$g" ]; then
        path=$TESTS_DIR/$g/$name.lsp
    else
        case $name in */*) tu_die "place : le groupe à plat $g attend un nom sans « / » : $2" ;; esac
        path=$TESTS_DIR/test-$g-$name.lsp
        gk=$(tu_flat_group "test-$g-$name")
        [ "${gk% *}" = "$g" ] \
            || tu_die "place : $path appartiendrait au groupe ${gk% *} (plus long préfixe) ; choisir un autre nom"
        m=$TESTS_DIR/test-$g.lsp
        if [ -f "$TU_REPO/$m" ] && ! tu_manifest_covers "$TU_REPO/$m" "$path"; then
            registers="$registers$m	(tu:load-test \"$path\")
"
        fi
    fi
    # Manifestes des autres groupes qui chargent nommément une suite de g.
    current=$(tu_current_suites "$g")
    for h in "${G_NAMES[@]}"; do
        [ "$h" != "$g" ] || continue
        tu_group_suites "$h" >/dev/null && continue
        [ -d "$TESTS/$h" ] && continue
        m=$TESTS_DIR/test-$h.lsp
        [ -f "$TU_REPO/$m" ] || continue
        tu_manifest_covers "$TU_REPO/$m" "$path" && continue
        listed=$(tu_forms_in tu:load-test "$TU_REPO/$m")
        while IFS= read -r sel; do
            [ -n "$sel" ] || continue
            if printf '%s\n' "$listed" | grep -qixF -- "$sel"; then
                registers="$registers$m	(tu:load-test \"$path\")
"
                break
            fi
        done <<EOF
$current
EOF
    done
    [ -e "$TU_REPO/$path" ] && tu_warn "$path existe déjà : compléter cette suite plutôt qu'en créer une"
    printf '%s\tsuite\t%s\n' "$g" "$path"
    tu_preludes_for "$g" "$path" | sed "s|^|$g	prelude	|"
    [ -z "$declare_var" ] || printf '%s\tdeclare\t%s\t%s\n' "$g" "$declare_var" "$declare_sel"
    printf '%s' "$registers" | sed '/^$/d' | sed "s|^|$g	register	|"
    return 0
}

[ "$command" = place ] && {
    [ ${#SELECTORS[@]} -eq 2 ] || tu_die "place attend GROUPE NOM"
    tu_place "${SELECTORS[0]}" "${SELECTORS[1]}"
    exit 0
}

[ "$command" = groups ] && { for g in ${G_NAMES[@]+"${G_NAMES[@]}"}; do printf '%s\n' "$g"; done; exit 0; }
[ ${#SELECTORS[@]} -gt 0 ] || tu_die "aucun sélecteur"
for s in "${SELECTORS[@]}"; do tu_resolve_selector "$s"; done

# Groupes dans l'ordre d'apparition.
GROUPS_ORDER=$(printf '%s' "$RESOLVED" | awk -F'\t' 'NF && !seen[$1]++ {print $1}')

# Moteur d'un groupe : déclaré, sinon défaut.
tu_engine_of() {
    local i
    if i=$(tu_group_index "$1"); then
        E_CAD=${G_CADS[$i]}; E_VIA=${G_VIAS[$i]}; E_OPTS=${G_OPTS[$i]}
    else
        E_CAD=$DEF_CAD; E_VIA=$DEF_VIA; E_OPTS=$DEF_OPTS
    fi
}

# Sélection d'un groupe : lignes « type<TAB>chemin », préludes compris, sans
# doublon. Les manifestes passent en tête : un ancien point d'entrée recharge
# le harnais, ce qui vide la liste des suites déjà chargées.
tu_group_selection() {
    local group=$1 g kind path p seen="
"
    while IFS='	' read -r g kind path; do
        [ "$g" = "$group" ] || continue
        while IFS= read -r p; do
            [ -n "$p" ] || continue
            case $seen in *"
$p
"*) ;; *) seen="$seen$p
"; printf 'prelude\t%s\n' "$p" ;; esac
        done <<EOF
$(tu_preludes_for "$group" "$path")
EOF
        case $seen in *"
$path
"*) ;; *) seen="$seen$path
"; printf '%s\t%s\n' "$kind" "$path" ;; esac
    done <<EOF
$(tu_manifests_first)
EOF
}

tu_manifests_first() {
    printf '%s' "$RESOLVED" | awk -F'\t' '$2 == "manifest"'
    printf '%s' "$RESOLVED" | awk -F'\t' 'NF && $2 != "manifest"'
}

if [ "$command" = list ]; then
    while IFS= read -r group; do
        [ -n "$group" ] || continue
        tu_engine_of "$group"
        printf '%s\tengine\t%s %s %s\n' "$group" "$E_CAD" "$E_VIA" "$E_OPTS"
        tu_group_selection "$group" | sed "s|^|$group	|"
    done <<EOF
$GROUPS_ORDER
EOF
    exit 0
fi
[ "$command" = run ] || [ "$command" = sources ] || tu_die "commande inconnue : $command"

# --- Crochets ----------------------------------------------------------------

HOOK_PREPARE=()
HOOK_CHECK=()
LAUNCHER_NAMES=()
LAUNCHER_FNS=()
PRE_ARGS=()
FINISH_ARGS=()

tu_on() {
    case $1 in
        prepare) HOOK_PREPARE+=("$2") ;;
        check) HOOK_CHECK+=("$2") ;;
        *) tu_die "tu_on : phase inconnue $1" ;;
    esac
}
tu_add_lisp() {
    case $1 in -l|-x) PRE_ARGS+=("$1" "$2") ;; *) tu_die "tu_add_lisp -l FICHIER | -x FORME" ;; esac
}
tu_add_finish() {
    [ "$1" = -x ] || tu_die "tu_add_finish -x FORME"
    FINISH_ARGS+=("-x" "$2")
}
tu_launcher() { LAUNCHER_NAMES+=("$1"); LAUNCHER_FNS+=("$2"); }

for h in ${HOOK_FILES[@]+"${HOOK_FILES[@]}"}; do
    case $h in /*|[A-Za-z]:*) ;; *) h=$TU_REPO/$h ;; esac
    [ -f "$h" ] || tu_die "crochet introuvable : $h"
    # shellcheck disable=SC1090
    . "$h" || tu_die "échec du crochet $h"
done

tu_launcher_fn() {
    local i=0
    while [ $i -lt ${#LAUNCHER_NAMES[@]} ]; do
        if [ "${LAUNCHER_NAMES[$i]}" = "$1" ]; then printf '%s' "${LAUNCHER_FNS[$i]}"; return 0; fi
        i=$((i + 1))
    done
    return 1
}

# --- Exécution d'un groupe ---------------------------------------------------

tu_trusted_paths() {
    local trusted=${TRUSTEDPATHS:-} d var
    local roots=("$TU_REPO" "$TU_WORKDIR" "$TU_OUTILS_ROOT")
    for var in $(compgen -e); do
        case $var in
            OUTILS_AUTOLISP_ROOT|OUTILS_AUTOLISP_ROOT_*|OUTILS_AUTOLISP_LOCAL_DIR|OUTILS_AUTOLISP_LOCAL_DIR_*)
                roots+=("${!var}") ;;
        esac
    done
    for d in "${roots[@]}"; do
        [ -d "$d" ] || continue
        d=$(tu_native "$(cd "$d" && pwd -P)")
        [ -z "$trusted" ] || trusted="$trusted;"
        trusted="$trusted$d/..."
    done
    printf '%s' "$trusted"
}

# Lance un processus CAO pour le mode scr ou un lanceur, et attend que le
# statut soit écrit, que le processus se termine ou que le délai expire.
tu_wait_status() {
    local pid=$1 start now status rc=0
    start=$(date +%s)
    while :; do
        status=$(tr -d '[:space:]' <"$STATUS" 2>/dev/null)
        if [ -n "$status" ] && [ "$status" != 99 ]; then break; fi
        if ! kill -0 "$pid" 2>/dev/null; then wait "$pid" || rc=$?; break; fi
        now=$(date +%s)
        if [ $((now - start)) -ge "$TIMEOUT" ]; then
            tu_warn "délai de $TIMEOUT s dépassé"
            kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
            return 124
        fi
        sleep 1
    done
    if kill -0 "$pid" 2>/dev/null; then
        sleep 2
        kill "$pid" 2>/dev/null
        wait "$pid" 2>/dev/null
    fi
    return $rc
}

tu_run_group() {
    local group=$1 kind path rc=0 status fn i opts dwg_args=() setqs junit_n entries
    tu_engine_of "$group"
    TU_GROUP=$group TU_CAD=$E_CAD TU_VIA=$E_VIA
    local label=$group
    [ "$label" = - ] && label=sans-groupe
    TU_WORKDIR=$WORKDIR_ROOT/$label-$TU_CAD
    mkdir -p "$TU_WORKDIR" || tu_die "workdir impossible : $TU_WORKDIR"
    TU_WORKDIR=$(cd "$TU_WORKDIR" && pwd -P)
    SELECTION=$TU_WORKDIR/selection.lsp
    OUT=$TU_WORKDIR/test.out
    ERR=$TU_WORKDIR/test.err
    STATUS=$TU_WORKDIR/test.status
    CONSOLE_OUT=$TU_WORKDIR/console.out
    CONSOLE_ERR=$TU_WORKDIR/console.err
    rm -f "$SELECTION" "$OUT" "$ERR" "$STATUS" "$CONSOLE_OUT" "$CONSOLE_ERR" \
          "$TU_WORKDIR/errors.log" "$TU_WORKDIR/run.scr" "$TU_WORKDIR/tests.scr"
    printf '99\n' >"$STATUS"
    TU_JUNIT=
    if [ -n "$JUNIT_DIR" ]; then
        mkdir -p "$JUNIT_DIR" || tu_die "JUNIT_DIR impossible : $JUNIT_DIR"
        TU_JUNIT=$(cd "$JUNIT_DIR" && pwd -P)/$TU_PROJECT-$label-$TU_CAD.xml
        rm -f "$TU_JUNIT"
    fi
    TU_DWG=
    if [ -n "$DWT" ]; then
        case $DWT in /*|[A-Za-z]:*) ;; *) DWT=$TU_REPO/$DWT ;; esac
        [ -f "$DWT" ] || tu_die "gabarit introuvable : $DWT"
        TU_DWG=$TU_WORKDIR/test.dwg
        cp "$DWT" "$TU_DWG" || tu_die "copie du gabarit impossible"
    fi
    PRE_ARGS=()
    FINISH_ARGS=()

    # Sélection.
    entries=$(tu_group_selection "$group")
    {
        printf '(tu:run-selection\n  (list\n'
        while IFS='	' read -r kind path; do
            [ -n "$kind" ] || continue
            printf '    (list %s %s)\n' "$(tu_lisp_str "$kind")" "$(tu_lisp_str "$(tu_native "$TU_REPO/$path")")"
        done <<EOF
$entries
EOF
        printf '))\n(princ "")\n'
    } >"$SELECTION"

    for fn in ${HOOK_PREPARE[@]+"${HOOK_PREPARE[@]}"}; do
        "$fn" || { tu_warn "crochet prepare $fn en échec"; return 1; }
    done

    setqs="(setq *tu:repo-dir* $(tu_lisp_str "$(tu_native "$TU_REPO")")"
    setqs="$setqs *outils-autolisp-root* $(tu_lisp_str "$(tu_native "$TU_OUTILS_ROOT")")"
    setqs="$setqs *tu:project-name* $(tu_lisp_str "$TU_PROJECT")"
    setqs="$setqs *tu:statusfile* $(tu_lisp_str "$(tu_native "$STATUS")")"
    setqs="$setqs *AUTOLISP_OUTFILE* $(tu_lisp_str "$(tu_native "$OUT")")"
    setqs="$setqs *AUTOLISP_ERRFILE* $(tu_lisp_str "$(tu_native "$ERR")")"
    setqs="$setqs *AUTOLISP_WORKDIR* $(tu_lisp_str "$(tu_native "$TU_WORKDIR")"))"
    local junit_form="(princ \"\")"
    [ -n "$TU_JUNIT" ] && junit_form="(setenv \"AUTOLISP_TEST_JUNIT\" $(tu_lisp_str "$(tu_native "$TU_JUNIT")"))"

    TRUSTEDPATHS=$(tu_trusted_paths); export TRUSTEDPATHS
    if [ "$TU_CAD" = clautolisp ] && [ -z "${APPDATA:-}" ]; then
        mkdir -p "$TU_WORKDIR/appdata"; APPDATA=$TU_WORKDIR/appdata; export APPDATA
    fi
    [ -n "$CASE_INSENSITIVE" ] && { CLAUTOLISPCASEINSENSITIVEPATHS=1; export CLAUTOLISPCASEINSENSITIVEPATHS; }
    if [ -n "$TU_JUNIT" ]; then AUTOLISP_TEST_JUNIT=$(tu_native "$TU_JUNIT"); export AUTOLISP_TEST_JUNIT; fi
    if [ -n "$ONLY" ]; then AUTOLISP_TEST_ONLY=$ONLY; export AUTOLISP_TEST_ONLY; fi
    if [ -n "$ONLY" ] && [ "$GROUP_COUNT" -gt 1 ]; then
        AUTOLISP_TEST_ONLY_LENIENT=1; export AUTOLISP_TEST_ONLY_LENIENT
    fi
    if [ -n "$SKIP" ]; then AUTOLISP_TEST_SKIP=$SKIP; export AUTOLISP_TEST_SKIP; fi

    printf '== %s : %s (%s) ; journaux : %s\n' "$label" "$TU_CAD" "$TU_VIA" "$TU_WORKDIR"
    set -f
    # shellcheck disable=SC2206
    opts=($E_OPTS)
    set +f
    [ -n "$TU_DWG" ] && dwg_args=(--dwg "$(tu_native "$TU_DWG")")
    local enc_args=()
    [ -n "$ENCODING" ] && enc_args=(-Esource "$ENCODING")
    local runner_lsp selection_lsp
    runner_lsp=$(tu_native "$TU_AT_DIR/run-tests.lsp")
    selection_lsp=$(tu_native "$SELECTION")

    case $TU_VIA in
        direct)
            [ "$TU_CAD" = clautolisp ] || { tu_warn "VIA=direct n'existe que pour clautolisp (CAD=$TU_CAD)"; return 1; }
            "$CLAUTOLISP_BIN" --no-init ${opts[@]+"${opts[@]}"} ${dwg_args[@]+"${dwg_args[@]}"} \
                ${enc_args[@]+"${enc_args[@]}"} -q -x "$setqs" \
                ${PRE_ARGS[@]+"${PRE_ARGS[@]}"} -l "$runner_lsp" -l "$selection_lsp" \
                -x '(C:MAIN)' ${FINISH_ARGS[@]+"${FINISH_ARGS[@]}"} -x '(quit)' \
                >"$CONSOLE_OUT" 2>"$CONSOLE_ERR" || rc=$?
            ;;
        alfe)
            "$ALFE_BIN" -norc "--$TU_CAD" ${opts[@]+"${opts[@]}"} ${dwg_args[@]+"${dwg_args[@]}"} \
                --workdir "$(tu_native "$TU_WORKDIR/alfe")" --keep-workdir \
                ${enc_args[@]+"${enc_args[@]}"} -x "$setqs" \
                ${PRE_ARGS[@]+"${PRE_ARGS[@]}"} -l "$runner_lsp" -l "$selection_lsp" \
                -x "$junit_form" -x '(C:MAIN)' ${FINISH_ARGS[@]+"${FINISH_ARGS[@]}"} --quit \
                >"$CONSOLE_OUT" 2>"$CONSOLE_ERR" || rc=$?
            ;;
        *)
            # Modes expérimentaux : script CAO (scr) ou lanceur de crochet.
            fn=
            if [ "$TU_VIA" != scr ]; then
                fn=$(tu_launcher_fn "$TU_VIA") || { tu_warn "mode inconnu : $TU_VIA"; return 1; }
            elif [ -z "$SCR_COMMAND" ]; then
                tu_warn "VIA=scr demande --scr-command (AUTOLISP_TEST_SCR_COMMAND)"; return 1
            fi
            {
                printf '%s\r\n' "$setqs"
                i=0
                while [ $i -lt ${#PRE_ARGS[@]} ]; do
                    if [ "${PRE_ARGS[$i]}" = -l ]; then
                        printf '(load %s)\r\n' "$(tu_lisp_str "${PRE_ARGS[$((i + 1))]}")"
                    else
                        printf '%s\r\n' "${PRE_ARGS[$((i + 1))]}"
                    fi
                    i=$((i + 2))
                done
                printf '%s\r\n' "$junit_form"
                printf '(load %s)\r\n' "$(tu_lisp_str "$runner_lsp")"
                printf '(load %s)\r\n' "$(tu_lisp_str "$selection_lsp")"
                printf '(tu:write-run-named-script %s (list' "$(tu_lisp_str "$(tu_native "$TU_WORKDIR/tests.scr")")"
                i=0
                while [ $i -lt ${#FINISH_ARGS[@]} ]; do
                    printf ' %s' "$(tu_lisp_str "${FINISH_ARGS[$((i + 1))]}")"
                    i=$((i + 2))
                done
                printf ' %s))\r\n' "$(tu_lisp_str "._QUIT _Y")"
                printf '_.SCRIPT\r\n%s\r\n' "$(tu_native "$TU_WORKDIR/tests.scr")"
            } >"$TU_WORKDIR/run.scr"
            if [ -n "$fn" ]; then
                "$fn" "$TU_DWG" "$TU_WORKDIR/run.scr" "$TU_WORKDIR" "$TIMEOUT" \
                    >"$CONSOLE_OUT" 2>"$CONSOLE_ERR" &
            else
                local cmd=$SCR_COMMAND
                cmd=${cmd//\{dwg\}/$(tu_native "$TU_DWG")}
                cmd=${cmd//\{script\}/$(tu_native "$TU_WORKDIR/run.scr")}
                cmd=${cmd//\{workdir\}/$(tu_native "$TU_WORKDIR")}
                eval "$cmd" >"$CONSOLE_OUT" 2>"$CONSOLE_ERR" &
            fi
            tu_wait_status $! || rc=$?
            # Le processus CAO est arrêté après le statut : seul le statut compte.
            status=$(tr -d '[:space:]' <"$STATUS" 2>/dev/null)
            if [ -n "$status" ] && [ "$status" != 99 ]; then rc=0; fi
            ;;
    esac

    [ -s "$OUT" ] && cat "$OUT"
    local n
    n=$(sed -n 's/^==== .* ==== Total: *\([0-9][0-9]*\).*/\1/p' "$OUT" 2>/dev/null | tail -1)
    TOTAL_ALL=$((TOTAL_ALL + ${n:-0}))
    status=$(tr -d '[:space:]' <"$STATUS" 2>/dev/null)
    local failed=
    if [ "$rc" -ne 0 ]; then tu_warn "$label : le moteur s'est terminé avec le code $rc"; failed=1; fi
    if [ "$status" != 0 ]; then tu_warn "$label : statut ${status:-absent}"; failed=1; fi
    # Un groupe qui, sous ONLY tolérant, n'exécute aucun test n'écrit pas de
    # rapport JUnit : ce n'est pas une erreur.
    if [ -n "$TU_JUNIT" ] && [ ! -s "$TU_JUNIT" ] \
       && ! { [ -n "${AUTOLISP_TEST_ONLY_LENIENT:-}" ] && [ "${n:-0}" -eq 0 ]; }; then
        tu_warn "$label : rapport JUnit absent : $TU_JUNIT"; failed=1
    fi
    for fn in ${HOOK_CHECK[@]+"${HOOK_CHECK[@]}"}; do
        "$fn" || { tu_warn "$label : crochet check $fn en échec"; failed=1; }
    done
    if [ -n "$failed" ]; then
        [ -s "$TU_WORKDIR/errors.log" ] && { printf -- '--- errors.log ---\n' >&2; cat "$TU_WORKDIR/errors.log" >&2; }
        [ -s "$CONSOLE_OUT" ] && { printf -- '--- console ---\n' >&2; tr -d '\000' <"$CONSOLE_OUT" >&2; }
        [ -s "$CONSOLE_ERR" ] && { printf -- '--- console (erreurs) ---\n' >&2; tr -d '\000' <"$CONSOLE_ERR" >&2; }
        return 1
    fi
    return 0
}

# --- Commande sources --------------------------------------------------------
# Charge seulement les préludes de la sélection d'un groupe (les crochets
# prepare s'appliquent, aucune suite n'est chargée, aucun test n'est lancé),
# sous clautolisp en direct, puis affiche les fichiers chargés par tu:load,
# tu:require, tu:load-all et tu:load-project, dans l'ordre :
#   G<TAB>source<TAB>CHEMIN            fichier chargé ;
#   G<TAB>failed<TAB>CHEMIN[<TAB>MSG]  chargement en échec.
# CHEMIN est relatif au dépôt quand il s'y trouve. Un LOAD natif écrit dans un
# prélude n'est pas relevé. Le moteur du groupe est repris s'il est
# clautolisp ; sinon ses sources sont lues sous clautolisp avec
# --sources-options. Le statut est non nul si la liste n'a pas pu être écrite ;
# les échecs de chargement figurent dans la liste.
tu_sources_group() {
    local group=$1 label=$1 kind path entries rc=0 status rel msg prefix
    local opts=() dwg_args=() enc_args=() setqs
    tu_engine_of "$group"
    [ "$label" = - ] && label=sans-groupe
    if [ "$E_CAD" != clautolisp ]; then
        tu_warn "$label : moteur $E_CAD ; sources lues sous clautolisp ($SOURCES_OPTS)"
        E_OPTS=$SOURCES_OPTS
    fi
    TU_GROUP=$group TU_CAD=clautolisp TU_VIA=direct
    TU_WORKDIR=$WORKDIR_ROOT/$label-sources
    mkdir -p "$TU_WORKDIR" || tu_die "workdir impossible : $TU_WORKDIR"
    TU_WORKDIR=$(cd "$TU_WORKDIR" && pwd -P)
    SELECTION=$TU_WORKDIR/selection.lsp
    LOADED=$TU_WORKDIR/sources.txt
    OUT=$TU_WORKDIR/test.out
    ERR=$TU_WORKDIR/test.err
    STATUS=$TU_WORKDIR/test.status
    CONSOLE_OUT=$TU_WORKDIR/console.out
    CONSOLE_ERR=$TU_WORKDIR/console.err
    rm -f "$SELECTION" "$LOADED" "$OUT" "$ERR" "$STATUS" "$CONSOLE_OUT" "$CONSOLE_ERR"
    TU_JUNIT=
    TU_DWG=
    if [ -n "$DWT" ]; then
        case $DWT in /*|[A-Za-z]:*) ;; *) DWT=$TU_REPO/$DWT ;; esac
        [ -f "$DWT" ] || tu_die "gabarit introuvable : $DWT"
        TU_DWG=$TU_WORKDIR/test.dwg
        cp "$DWT" "$TU_DWG" || tu_die "copie du gabarit impossible"
    fi
    PRE_ARGS=()
    FINISH_ARGS=()

    entries=$(tu_group_selection "$group")
    {
        while IFS='	' read -r kind path; do
            [ "$kind" = prelude ] || continue
            printf '(tu:require %s)\n' "$(tu_lisp_str "$(tu_native "$TU_REPO/$path")")"
        done <<EOF
$entries
EOF
        printf '(princ "")\n'
    } >"$SELECTION"

    for fn in ${HOOK_PREPARE[@]+"${HOOK_PREPARE[@]}"}; do
        "$fn" || { tu_warn "crochet prepare $fn en échec"; return 1; }
    done

    setqs="(setq *tu:repo-dir* $(tu_lisp_str "$(tu_native "$TU_REPO")")"
    setqs="$setqs *outils-autolisp-root* $(tu_lisp_str "$(tu_native "$TU_OUTILS_ROOT")")"
    setqs="$setqs *tu:project-name* $(tu_lisp_str "$TU_PROJECT")"
    setqs="$setqs *tu:statusfile* $(tu_lisp_str "$(tu_native "$STATUS")")"
    setqs="$setqs *AUTOLISP_OUTFILE* $(tu_lisp_str "$(tu_native "$OUT")")"
    setqs="$setqs *AUTOLISP_ERRFILE* $(tu_lisp_str "$(tu_native "$ERR")")"
    setqs="$setqs *AUTOLISP_WORKDIR* $(tu_lisp_str "$(tu_native "$TU_WORKDIR")"))"
    TRUSTEDPATHS=$(tu_trusted_paths); export TRUSTEDPATHS
    if [ -z "${APPDATA:-}" ]; then
        mkdir -p "$TU_WORKDIR/appdata"; APPDATA=$TU_WORKDIR/appdata; export APPDATA
    fi
    [ -n "$CASE_INSENSITIVE" ] && { CLAUTOLISPCASEINSENSITIVEPATHS=1; export CLAUTOLISPCASEINSENSITIVEPATHS; }
    set -f
    # shellcheck disable=SC2206
    opts=($E_OPTS)
    set +f
    [ -n "$TU_DWG" ] && dwg_args=(--dwg "$(tu_native "$TU_DWG")")
    [ -n "$ENCODING" ] && enc_args=(-Esource "$ENCODING")
    "$CLAUTOLISP_BIN" --no-init ${opts[@]+"${opts[@]}"} ${dwg_args[@]+"${dwg_args[@]}"} \
        ${enc_args[@]+"${enc_args[@]}"} -q -x "$setqs" \
        ${PRE_ARGS[@]+"${PRE_ARGS[@]}"} -l "$(tu_native "$TU_AT_DIR/run-tests.lsp")" \
        -l "$(tu_native "$SELECTION")" \
        -x "(tu:write-loaded-sources $(tu_lisp_str "$(tu_native "$LOADED")"))" -x '(quit)' \
        >"$CONSOLE_OUT" 2>"$CONSOLE_ERR" || rc=$?
    if [ ! -f "$LOADED" ]; then
        tu_warn "$label : liste des sources non écrite (code $rc)"
        [ -s "$CONSOLE_OUT" ] && { printf -- '--- console ---\n' >&2; tr -d '\000' <"$CONSOLE_OUT" >&2; }
        [ -s "$CONSOLE_ERR" ] && { printf -- '--- console (erreurs) ---\n' >&2; tr -d '\000' <"$CONSOLE_ERR" >&2; }
        return 1
    fi
    prefix=$(tu_native "$TU_REPO")/
    while IFS='	' read -r status path msg; do
        path=${path%$'\r'}; msg=${msg%$'\r'}
        [ -n "$path" ] || continue
        rel=${path#"$prefix"}
        case $status in
            ok) printf '%s\tsource\t%s\n' "$group" "$rel" ;;
            *) if [ -n "$msg" ]; then printf '%s\tfailed\t%s\t%s\n' "$group" "$rel" "$msg"
               else printf '%s\tfailed\t%s\n' "$group" "$rel"; fi ;;
        esac
    done <"$LOADED"
    return 0
}

if [ "$command" = sources ]; then
    overall=0
    while IFS= read -r group; do
        [ -n "$group" ] || continue
        tu_sources_group "$group" || overall=1
    done <<EOF
$GROUPS_ORDER
EOF
    exit $overall
fi

overall=0
TOTAL_ALL=0
GROUP_COUNT=$(printf '%s\n' "$GROUPS_ORDER" | grep -c .)
while IFS= read -r group; do
    [ -n "$group" ] || continue
    tu_run_group "$group" || overall=1
done <<EOF
$GROUPS_ORDER
EOF
if [ -n "$ONLY" ] && [ "$GROUP_COUNT" -gt 1 ] && [ "$TOTAL_ALL" -eq 0 ]; then
    tu_warn "ONLY=$ONLY ne retient aucun test dans aucun groupe"
    overall=1
fi
exit $overall
