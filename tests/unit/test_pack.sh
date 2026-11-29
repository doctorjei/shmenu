#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for scripts/pack.sh — the one-flag size reducer.
#
# `--pack` runs strip -> rename -> encode; no flag is the identity. The packed
# artifact must run under the shell in the test matrix and produce byte-identical
# output. The stripper's hard cases (here-document bodies, multi-line quoted
# strings, continued lines) and the renamer's safety rule (an English-word
# identifier that also appears in a message is left alone) are exercised by the
# fixture itself.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
. "$TESTS_DIR/lib/test_framework.sh"

PACKER="$TESTS_DIR/../scripts/pack.sh"
SH_CMD="${TUISH_TEST_SHELL:-sh}"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

printf 'Unit tests: packer (%s)\n' "$SH_CMD"

cat > "$TMP/app.sh" <<'APP'
#!/bin/sh
# A full-line comment that must not survive.
marker=one
_flagged_x=0
echo "$marker"
echo one

# Another comment, with an apostrophe: it's fine.
_cat=$(cat <<'EOF'
# this line is DATA inside a here-document
  two spaces

EOF
)
printf '%s\n' "$_cat"

# A multi-line single-quoted value: neither the # nor the blank below is a
# comment.
_v='first
# still data
second'
printf '%s\n' "$_v"

printf '%s\n' 'x # y is not a comment here'
# 'marker' is an English word identifier used in a message: the conservative
# renamer must leave it alone, or this line's output changes.
printf '%s\n' "the marker word"
_flagged_x=1
printf '%s\n' "$_flagged_x"
# A continued command: the next line belongs to it and must not be dropped.
printf '%s\n' \
  'continued'
echo done
APP

# ── identity: no flag leaves the app exactly as it is ───────────────────────
sh "$PACKER" "$TMP/app.sh" > "$TMP/same.sh" 2> "$TMP/err0"
assert_eq "$?" 0 'identity: exits 0'
if cmp -s "$TMP/app.sh" "$TMP/same.sh"
then same=yes
else same=no
fi
assert_eq "$same" yes 'identity: byte-for-byte copy'

# ── --pack ──────────────────────────────────────────────────────────────────
sh "$PACKER" --pack "$TMP/app.sh" > "$TMP/packed.sh" 2> "$TMP/err"
assert_eq "$?" 0 'pack: exits 0'
assert_eq "$(cat "$TMP/err")" "" 'pack: silent on success'
test -s "$TMP/packed.sh" && nonempty=yes || nonempty=no
assert_eq "$nonempty" yes 'pack: emits an artifact'

if $SH_CMD -n "$TMP/packed.sh" 2>/dev/null
then parses=yes
else parses=no
fi
assert_eq "$parses" yes 'pack: artifact parses'

if grep -q 'A full-line comment' "$TMP/packed.sh"
then c=survived
else c=gone
fi
assert_eq "$c" gone 'strip: full-line comments dropped'
if grep -q '# this line is DATA' "$TMP/packed.sh"
then d=kept
else d=lost
fi
assert_eq "$d" kept 'strip: here-document data kept'
if grep -q '# still data' "$TMP/packed.sh"
then m=kept
else m=lost
fi
assert_eq "$m" kept 'strip: multi-line string data kept'
if grep -q "continued'" "$TMP/packed.sh"
then k=kept
else k=lost
fi
assert_eq "$k" kept 'strip: continued line kept'

if grep -q '^_shmenu_sed=' "$TMP/packed.sh"
then sd=yes
else sd=no
fi
assert_eq "$sd" yes 'encode: sed table emitted'
if grep -q 'LC_ALL=C sed' "$TMP/packed.sh"
then lc=yes
else lc=no
fi
assert_eq "$lc" yes 'encode: decode runs under LC_ALL=C'

# ── behaviour: same bytes out, as a file and from stdin ─────────────────────
$SH_CMD "$TMP/app.sh" > "$TMP/orig.out" 2>&1
$SH_CMD "$TMP/packed.sh" > "$TMP/packed.out" 2>&1
if cmp -s "$TMP/orig.out" "$TMP/packed.out"
then same=yes
else same=no
fi
assert_eq "$same" yes 'run: packed output is byte-identical'
$SH_CMD < "$TMP/packed.sh" > "$TMP/stdin.out" 2>&1
if cmp -s "$TMP/orig.out" "$TMP/stdin.out"
then si=yes
else si=no
fi
assert_eq "$si" yes 'run: works when piped to the shell'

test_summary
