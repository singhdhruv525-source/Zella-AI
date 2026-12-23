#!/usr/bin/env bash
# zella_collation_matches: C, C.UTF-8, C.utf8 and POSIX all count as C (byte order); icu:<locale> must match exactly.
set -u; HERE="$(cd "$(dirname "$0")" && pwd)"; . "$HERE/collation.sh" || { echo "FAIL no collation.sh"; exit 1; }
f=0; t() { zella_collation_matches "$1" "$2"; r=$?; [ "$r" = "$3" ] && echo "PASS $1 vs $2" || { echo "FAIL $1 vs $2 (got $r, want $3)"; f=$((f+1)); }; }
t C C 0; t C C.UTF-8 0; t C C.utf8 0; t C POSIX 0; t C en_US.UTF-8 1; t icu:und icu:und 0; t icu:und C 1; t C icu:und 1
echo "$f failed"; [ "$f" = 0 ]
