#!/bin/sh
# Tables org (µs par opération) depuis les fichiers build/bench-<moteur>.txt.
# Usage : scripts/benchmark-report.sh build/bench-*.txt
for op in build get update map; do
  printf '\n** Opération =%s=\n\n' "$op"
  for f in "$@"; do
    eng=$(sed -n 's/^RESULT|\([^|]*\)|.*/\1/p' "$f" | head -1)
    [ -n "$eng" ] || continue
    printf '*** %s\n\n| n | a-list | ah | ch | ah/ch | a-list/ch |\n|---+---+---+---+---+---|\n' "$eng"
    for n in 5 50 500 5000; do
      awk -F'|' -v e="$eng" -v o="$op" -v n="$n" '
        $1=="RESULT" && $2==e && $5==o && $4==n { v[$3]=$6 }
        function b(x, m) { return (x+0==m+0) ? "*" x "*" : x }
        END { a=v["alist"]; h=v["ah"]; c=v["ch"];
              m=a; if (h+0<m+0) m=h; if (c+0<m+0) m=c;
              printf "| %d | %s | %s | %s | %s | %s |\n", n, b(a,m), b(h,m), b(c,m),
                (c>0? sprintf("%.2f", h/c):"-"), (c>0? sprintf("%.2f", a/c):"-") }' "$f"
    done
    printf '\n'
  done
done
