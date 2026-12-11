#!/bin/sh
# POSIX sh — audit the repository against the shared version rules:
# https://gitlab.com/informatimago/rules/-/blob/master/version-rules.md
#
# Checks the topological invariants: I1 (release-* is a tag-only
# namespace, tags annotated), I3 (ancestry order within a series),
# I5 (version-* pointers sit exactly on the newest release), I6
# (maint-* carries its series), I7 (no orphaned release). I2, I4 and
# I8 are policy rather than topology — see version-rules.md § 6.
#
# Project-independent: it reads nothing but git refs. Drop it into any
# project that follows the rules (usually as scripts/check-versions.sh,
# wired to a `make check-versions' target) and run it from the top of a
# work tree. The canonical copy lives in the rules repository above;
# fix it there, then re-vendor.
#
# Exits non-zero if any invariant is violated; prints one line per
# check. Read-only: never creates, moves or deletes a ref.
#
# Local exceptions (outils-autolisp): refs listed in
# scripts/check-versions.exceptions (or $CHECK_VERSIONS_EXCEPTIONS) as
# `<branch|tag> <name> <commit>' are excused from I1 and from the
# deprecated-format note, as long as they still point at that commit;
# a listed ref that has moved is a failure.
#
# Scope: the local repository. Remote-tracking refs (origin/*) are used
# for the branch checks when they exist, so a stale local checkout does
# not produce false failures; run `git fetch --prune --tags` first.
# The trunk may be called `master' or `main'.

set -u

fail=0
note() { printf '  %s\n' "$*"; }
ok()   { printf 'ok    %s\n' "$*"; }
bad()  { printf 'FAIL  %s\n' "$*"; fail=$((fail + 1)); }

# --- inventory --------------------------------------------------------
# Release tags: release-M.m.d, excluding pre-releases (-rcN).
releases=$(git tag --list 'release-*' \
           | grep -E '^release-[0-9]+\.[0-9]+\.[0-9]+$' \
           | sort -t. -k1,1V -k2,2n -k3,3n)

if [ -z "$releases" ]; then
    bad "I1: no release-M.m.d tags found"
    exit 1
fi

series=$(echo "$releases" | sed -e 's/^release-//' -e 's/\.[0-9]*$//' | sort -u -V)
majors=$(echo "$series" | cut -d. -f1 | sort -u -V)

# A branch ref, preferring origin/ when present.
branch_sha() {
    git rev-parse --verify -q "refs/remotes/origin/$1" 2>/dev/null \
        || git rev-parse --verify -q "refs/heads/$1" 2>/dev/null
}
has_branch() { [ -n "$(branch_sha "$1")" ]; }

# --- explicit exceptions ---------------------------------------------
exceptions_file=${CHECK_VERSIONS_EXCEPTIONS:-scripts/check-versions.exceptions}
exceptions=""
[ -f "$exceptions_file" ] && \
    exceptions=$(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$exceptions_file")

# excepted KIND NAME: true when NAME is listed and still at its commit.
excepted() {
    want=$(echo "$exceptions" | awk -v k="$1" -v n="$2" '$1 == k && $2 == n { print $3 }')
    [ -n "$want" ] || return 1
    if [ "$1" = branch ]; then
        got=$(branch_sha "$2")
    else
        got=$(git rev-parse --verify -q "refs/tags/$2^{commit}")
    fi
    [ "$got" = "$want" ]
}

# Newest release tag of a series (highest d).
newest_of_series() {
    echo "$releases" | grep -E "^release-$1\.[0-9]+$" | sort -t. -k3,3n | tail -1
}

# --- I1: release-* is a tag-only namespace ---------------------------
# Full refnames stripped by position, not %(refname:short): a branch that
# shares its name with a tag would come out as `heads/<name>' and miss
# its exception.
stray=$( { git for-each-ref --format='%(refname:lstrip=2)' 'refs/heads/release-*'
           git for-each-ref --format='%(refname:lstrip=3)' 'refs/remotes/origin/release-*'
         } | sort -u)
excused=""
unexcused=""
for b in $stray; do
    if excepted branch "$b"; then excused="$excused $b"; else unexcused="$unexcused $b"; fi
done
stray=$unexcused
[ -n "$excused" ] && \
    printf 'note  I1: %s legacy release-* branch(es) excused by %s\n' \
           "$(echo $excused | wc -w | tr -d ' ')" "$exceptions_file"
if [ -n "$stray" ]; then
    bad "I1: branches in the release-* namespace (reserved for tags)"
    for b in $stray; do note "$b"; done
else
    ok "I1: release-* is tags only"
fi

for t in $releases; do
    if [ "$(git cat-file -t "$t" 2>/dev/null)" != tag ]; then
        bad "I1: $t is not an annotated tag"
    fi
done

# --- I3: ancestry order within each series ---------------------------
for s in $series; do
    prev=""
    for t in $(echo "$releases" | grep -E "^release-$s\.[0-9]+$" | sort -t. -k3,3n); do
        if [ -n "$prev" ]; then
            if ! git merge-base --is-ancestor "$prev^{commit}" "$t^{commit}"; then
                bad "I3: $prev is not an ancestor of $t (same series)"
            fi
        fi
        prev=$t
    done
done
[ $fail -eq 0 ] && ok "I3: releases ordered by ancestry within every series"

# --- I5: pointers sit exactly on the newest release ------------------
for s in $series; do
    newest=$(newest_of_series "$s")
    want=$(git rev-parse "$newest^{commit}")
    if has_branch "version-$s"; then
        got=$(branch_sha "version-$s")
        if [ "$got" = "$want" ]; then
            ok "I5: version-$s == $newest"
        else
            bad "I5: version-$s is at $(echo "$got" | cut -c1-8), expected $newest ($(echo "$want" | cut -c1-8))"
        fi
    else
        bad "I5: version-$s is missing (newest release of the series: $newest)"
    fi
done

for M in $majors; do
    top=$(echo "$series" | grep -E "^$M\." | sort -V | tail -1)
    newest=$(newest_of_series "$top")
    want=$(git rev-parse "$newest^{commit}")
    if has_branch "version-$M"; then
        got=$(branch_sha "version-$M")
        if [ "$got" = "$want" ]; then
            ok "I5: version-$M == $newest"
        else
            bad "I5: version-$M is at $(echo "$got" | cut -c1-8), expected $newest ($(echo "$want" | cut -c1-8))"
        fi
    else
        bad "I5: version-$M is missing (newest release of major $M: $newest)"
    fi
done

# --- I6: maintenance lines carry their series ------------------------
for s in $series; do
    has_branch "maint-$s" || continue
    tip=$(branch_sha "maint-$s")
    for t in $(echo "$releases" | grep -E "^release-$s\.[0-9]+$"); do
        if ! git merge-base --is-ancestor "$t^{commit}" "$tip"; then
            bad "I6: maint-$s does not contain $t"
        fi
    done
    ok "I6: maint-$s contains every release-$s.*"
done

# --- I7: no orphaned release -----------------------------------------
lines=$(git for-each-ref --format='%(refname)' \
            'refs/heads/master' 'refs/remotes/origin/master' \
            'refs/heads/main' 'refs/remotes/origin/main' \
            'refs/heads/maint-*' 'refs/remotes/origin/maint-*' \
            'refs/heads/dev-*' 'refs/remotes/origin/dev-*')
for t in $releases; do
    c=$(git rev-parse "$t^{commit}")
    found=no
    for l in $lines; do
        if git merge-base --is-ancestor "$c" "$l" 2>/dev/null; then found=yes; break; fi
    done
    [ "$found" = yes ] || bad "I7: $t is not reachable from the trunk or any maint-*/dev-* line"
done
ok "I7: every release is reachable from a development line"

# --- informational: deprecated tag formats (version-rules.md § 3.2) ---
# Not a violation: existing vM.m.d / <program>-vA.B.C tags are published
# refs and stay. Reported so nobody starts creating them again.
legacy=0
for t in $(git tag --list | grep -v '^release-' \
           | grep -E '^(v[0-9]|[a-z][a-z0-9-]*-v?[0-9])'); do
    excepted tag "$t" || legacy=$((legacy + 1))
done

# A listed exception whose ref has moved is no longer excused.
echo "$exceptions" | while read -r kind name want; do
    [ -n "$kind" ] || continue
    if [ "$kind" = branch ]; then
        got=$(branch_sha "$name")
    else
        got=$(git rev-parse --verify -q "refs/tags/$name^{commit}")
    fi
    if [ -z "$got" ]; then
        printf 'note  exception %s %s: ref gone, entry can be removed\n' "$kind" "$name"
    elif [ "$got" != "$want" ]; then
        printf 'FAIL  exception %s %s: now at %s, listed at %s\n' "$kind" "$name" \
               "$(echo "$got" | cut -c1-8)" "$(echo "$want" | cut -c1-8)"
    fi
done > "${TMPDIR:-/tmp}/check-versions.$$"
cat "${TMPDIR:-/tmp}/check-versions.$$"
fail=$((fail + $(grep -c '^FAIL' "${TMPDIR:-/tmp}/check-versions.$$")))
rm -f "${TMPDIR:-/tmp}/check-versions.$$"

[ "${legacy:-0}" -gt 0 ] && \
    printf 'note  %s tag(s) in a deprecated format (vM.m.d, <program>-vA.B.C) — kept, but create no more\n' "$legacy"

# --- summary ----------------------------------------------------------
printf '\n'
if [ $fail -eq 0 ]; then
    printf 'check-versions: %s releases, %s series — all invariants hold.\n' \
           "$(echo "$releases" | wc -l | tr -d ' ')" \
           "$(echo "$series"   | wc -l | tr -d ' ')"
    exit 0
fi
printf 'check-versions: %s violation(s) — see\n  %s\n' "$fail" \
       "https://gitlab.com/informatimago/rules/-/blob/master/version-rules.md"
exit 1
