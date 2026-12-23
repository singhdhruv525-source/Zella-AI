# zella_collation_matches <wanted> <have>: whether a database's collation is the one asked for (ZPG_COLLATION).
# C, C.UTF-8, C.utf8 and POSIX all sort text by byte (code point) order, so each counts as C: the server's default
# varies (C here, C.UTF-8 on the deploy session's server). icu:<locale> must match exactly.
zella_collation_matches() {
  case "$1:$2" in C:C|C:C.UTF-8|C:C.utf8|C:POSIX) return 0;; esac
  [ "$1" = "$2" ]
}
