#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for scripts/pack.sh — the size-reducer.
#
# The artifact is the subject: the packed script must run under the shell in the
# test matrix and produce byte-identical output to the original. The stripper's
# hard cases (here-document bodies, multi-line quoted strings, continued lines)
# are exercised by the fixture itself; the packed artifact is also checked as
# text, so a dropped comment or an eaten data line fails loudly.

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
echo one

# Another comment, with an apostrophe: it's fine.
_cat=$(cat <<'EOF'
# this line is DATA inside a here-document
  two spaces

EOF
)
printf '%s\n' "$_cat"

# A multi-line single-quoted value: neither the # nor the blank line below is
# a comment.
_v='first
# still data
second'
printf '%s\n' "$_v"

printf '%s\n' 'x # y is not a comment here'
# A continued command: the next line belongs to it and must not be dropped.
printf '%s\n' \
  'continued'
echo done
APP

sh "$PACKER" "$TMP/app.sh" > "$TMP/packed.sh" 2> "$TMP/err"
assert_eq "$?" 0 'pack: exits 0'
assert_eq "$(cat "$TMP/err")" "" 'pack: silent on success'
test -s "$TMP/packed.sh" && nonempty=yes || nonempty=no
assert_eq "$nonempty" yes 'pack: emits an artifact'

if $SH_CMD -n "$TMP/packed.sh" 2>/dev/null
then parses=yes
else parses=no
fi
assert_eq "$parses" yes 'pack: artifact parses'

# The comment lines are gone from the artifact; the data is not.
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

# Default is the plain stripped script: no wrapper, no eval, so parse-time
# aliases keep working.
if grep -q '_shmenu_sed=' "$TMP/packed.sh"
then w=present
else w=absent
fi
assert_eq "$w" absent 'plain: no eval wrapper by default'

# Behaviour: same bytes out, as a file and from stdin.
$SH_CMD "$TMP/app.sh" > "$TMP/orig.out" 2>&1
$SH_CMD "$TMP/packed.sh" > "$TMP/packed.out" 2>&1
if cmp -s "$TMP/orig.out" "$TMP/packed.out"
then same=yes
else same=no
fi
assert_eq "$same" yes 'run: plain output is byte-identical'
$SH_CMD < "$TMP/packed.sh" > "$TMP/stdin.out" 2>&1
if cmp -s "$TMP/orig.out" "$TMP/stdin.out"
then si=yes
else si=no
fi
assert_eq "$si" yes 'run: plain works when piped to the shell'

# ── encoded mode: generated token table + eval wrapper ──────────────────────
NTOK_MAX=23 sh "$PACKER" "$TMP/app.sh" > "$TMP/enc.sh" 2> "$TMP/err2"
assert_eq "$(cat "$TMP/err2")" "" 'encode: silent on success'
if grep -q '^_shmenu_sed=' "$TMP/enc.sh"
then sd=yes
else sd=no
fi
assert_eq "$sd" yes 'encode: sed table emitted'
$SH_CMD -n "$TMP/enc.sh" 2>/dev/null && ep=yes || ep=no
assert_eq "$ep" yes 'encode: artifact parses'
$SH_CMD "$TMP/enc.sh" > "$TMP/enc.out" 2>&1
if cmp -s "$TMP/orig.out" "$TMP/enc.out"
then es=yes
else es=no
fi
assert_eq "$es" yes 'encode: output is byte-identical'
$SH_CMD < "$TMP/enc.sh" > "$TMP/enc-stdin.out" 2>&1
if cmp -s "$TMP/orig.out" "$TMP/enc-stdin.out"
then esi=yes
else esi=no
fi
assert_eq "$esi" yes 'encode: works when piped to the shell'

test_summary
