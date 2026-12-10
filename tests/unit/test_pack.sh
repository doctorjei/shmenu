#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for scripts/pack.sh — the level-based size reducer.
#
# Levels -1..4 and two deliveries: the default gzip/RPM wrapper and the raw
# `--embedded` artifact. The contract under test:
#   - pristine is byte-for-byte;
#   - every level's artifact parses and prints exactly what the input prints;
#   - the custom decode (word tokens + BPE + RLE, shipped and generated
#     tables) is byte-exact;
#   - no level ever emits a bigger artifact than level 0;
#   - the flag grammar (aliases, redundant pairs, conflicts) is exact;
#   - success is silent and the same input packs to the same bytes.
#
# The stripper's hard cases (here-document bodies, multi-line quoted strings,
# continued lines) and the renamer's safety rule (an English-word identifier
# that also appears in a message is left alone) are exercised by the fixture.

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

# A run-heavy script: long ASCII space runs, repeated glyph runs, and repeated
# ASCII units exercise the RLE stage and both rule tables.
{
	cat <<'HDR'
#!/bin/sh
_wide='安装'
printf 'loc=%s|%s|%s\n' "${LC_ALL-unset}" "${LANG-unset}" "${#_wide}"
echo start
HDR
	i=0
	while test "$i" -lt 60
	do
		printf "printf '%%s\\\\n' '%s'\n" "                                                  indented $i"
		printf "printf '%%s\\\\n' '%s'\n" "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
		printf "printf '%%s\\\\n' '%s'\n" "		tab-and-space-and-space-and-space-$i"
		i=$((i + 1))
	done
	printf 'echo end\n'
} > "$TMP/runs.sh"

# A payload with literal escape bytes and long runs: the RLE branch must not
# be disabled, and the literal escapes must decode back exactly.
{
	printf '#!/bin/sh\n'
	i=0
	while test "$i" -lt 120
	do
		sp=$(printf '%100s' '')
		printf "printf '%%s\\\\n' '%s|%s'\n" "$sp" "$i"
		i=$((i + 1))
	done
	_bel=$(printf '\007')
	_del=$(printf '\177')
	printf 'printf %s %s\n' "'%s\\n'" "'lit:${_bel}:${_del}:end'"
	printf 'echo done\n'
} > "$TMP/escapes.sh"

# A glyph-heavy payload: varied CJK, Korean, box glyphs and accents repeated
# enough that byte-level BPE merges across character boundaries. Its embedded
# artifact is valid UTF-8 only with --ksh93.
{
	printf '#!/bin/sh\n'
	i=0
	while test "$i" -lt 120
	do
		case $((i % 6)) in
			0) printf "printf '%%s\\\\n' '%s'\n" '日本語のテキストを表示します' ;;
			1) printf "printf '%%s\\\\n' '%s'\n" '中文文本在这里显示' ;;
			2) printf "printf '%%s\\\\n' '%s'\n" '한국어 텍스트 표시' ;;
			3) printf "printf '%%s\\\\n' '%s'\n" '你好，世界！这是测试。' ;;
			4) printf "printf '%%s\\\\n' '%s'\n" '╭─┬─╮ ╰─┴─╯ ┃ │ ─ ┏ ┓ ┗ ┛' ;;
			5) printf "printf '%%s\\\\n' '%s'\n" 'café naïve résumé — em-dash, 「quote」' ;;
		esac
		i=$((i + 1))
	done
} > "$TMP/glyph.sh"

# Long space runs inside quoted data: BPE chains them into 0x01 tokens, which
# bash 5.2 collapses if the rule table is a quoted here-document inside $(...).
{
	printf '#!/bin/sh\n'
	printf 'echo %-30s END\n' "'a b'"
	printf 'echo %-30s END\n' "'a  b'"
	printf 'echo %-30s END\n' "'a      b'"
	printf 'echo %-30s END\n' "'a             b'"
} > "$TMP/spaces.sh"

$SH_CMD "$TMP/app.sh" > "$TMP/app.ref" 2>&1
$SH_CMD "$TMP/escapes.sh" > "$TMP/escapes.ref" 2>&1
$SH_CMD "$TMP/glyph.sh" > "$TMP/glyph.ref" 2>&1
$SH_CMD "$TMP/spaces.sh" > "$TMP/spaces.ref" 2>&1
# A UTF-8 locale makes the RLE/glyph path and the wrapper's locale restore
# observable: the payload must still see the caller's locale.
LC_ALL=C.UTF-8 $SH_CMD "$TMP/runs.sh" > "$TMP/runs.ref" 2>&1

_size () { wc -c < "$1"; }

# valid_utf8 FILE: well-formed UTF-8, byte by byte (LC_ALL=C awk).
valid_utf8 () {
	LC_ALL=C awk '
	BEGIN { for (v = 1; v <= 255; v++) VAL[sprintf("%c", v)] = v }
	{
		need = 0
		n = length($0)
		for (i = 1; i <= n; i++) {
			v = VAL[substr($0, i, 1)]
			if (need > 0) {
				if (v < 128 || v >= 192) exit 1
				need--
			} else if (v > 127) {
				if (v >= 194 && v <= 223) need = 1
				else if (v >= 224 && v <= 239) need = 2
				else if (v >= 240 && v <= 244) need = 3
				else exit 1
			}
		}
		if (need > 0) exit 1
	}
	' "$1"
}

# ── pristine: byte-for-byte, both spellings ─────────────────────────────────
$SH_CMD "$PACKER" --pristine "$TMP/app.sh" > "$TMP/p1.sh" 2> "$TMP/err1"
assert_eq "$?" 0 'pristine: exits 0'
assert_eq "$(cat "$TMP/err1")" "" 'pristine: silent'
if cmp -s "$TMP/app.sh" "$TMP/p1.sh"; then s=yes; else s=no; fi
assert_eq "$s" yes 'pristine: byte-for-byte copy'

$SH_CMD "$PACKER" --pack=-1 "$TMP/app.sh" > "$TMP/p2.sh" 2> /dev/null
if cmp -s "$TMP/app.sh" "$TMP/p2.sh"; then s=yes; else s=no; fi
assert_eq "$s" yes '--pack=-1: same pristine copy'

# ── level 0: embedded strip/rename ──────────────────────────────────────────
$SH_CMD "$PACKER" --pack=0 --embedded "$TMP/app.sh" > "$TMP/e0.sh" 2> "$TMP/err"
assert_eq "$?" 0 'level 0 embedded: exits 0'
assert_eq "$(cat "$TMP/err")" "" 'level 0 embedded: silent'
if $SH_CMD -n "$TMP/e0.sh" 2>/dev/null; then p=yes; else p=no; fi
assert_eq "$p" yes 'level 0 embedded: parses'
if grep -q 'A full-line comment' "$TMP/e0.sh"; then c=survived; else c=gone; fi
assert_eq "$c" gone 'strip: full-line comments dropped'
if grep -q '# this line is DATA' "$TMP/e0.sh"; then d=kept; else d=lost; fi
assert_eq "$d" kept 'strip: here-document data kept'
if grep -q '# still data' "$TMP/e0.sh"; then m=kept; else m=lost; fi
assert_eq "$m" kept 'strip: multi-line string data kept'
if grep -q "continued'" "$TMP/e0.sh"; then k=kept; else k=lost; fi
assert_eq "$k" kept 'strip: continued line kept'
$SH_CMD "$TMP/e0.sh" > "$TMP/e0.out" 2>&1 || :
if cmp -s "$TMP/app.ref" "$TMP/e0.out"; then r=yes; else r=no; fi
assert_eq "$r" yes 'level 0 embedded: output identical'

# ── default delivery: gzip + RPM + base64 ───────────────────────────────────
$SH_CMD "$PACKER" --pack=0 "$TMP/app.sh" > "$TMP/d0.sh" 2> "$TMP/err"
assert_eq "$?" 0 'level 0 default: exits 0'
assert_eq "$(cat "$TMP/err")" "" 'level 0 default: silent'
if grep -q '_shmenu_dec' "$TMP/d0.sh"; then g=yes; else g=no; fi
assert_eq "$g" yes 'default: decoder wrapper present'
if grep -q 'tail -c +214 | gunzip' "$TMP/d0.sh"; then g=yes; else g=no; fi
assert_eq "$g" yes 'default: gunzip path present'
if grep -q 'rpm2cpio' "$TMP/d0.sh"; then g=yes; else g=no; fi
assert_eq "$g" yes 'default: rpm2cpio fallback present'
if $SH_CMD -n "$TMP/d0.sh" 2>/dev/null; then p=yes; else p=no; fi
assert_eq "$p" yes 'default: parses'
$SH_CMD "$TMP/d0.sh" > "$TMP/d0.out" 2>&1 || :
if cmp -s "$TMP/app.ref" "$TMP/d0.out"; then r=yes; else r=no; fi
assert_eq "$r" yes 'default: output identical'
$SH_CMD < "$TMP/d0.sh" > "$TMP/d0i.out" 2>&1 || :
if cmp -s "$TMP/app.ref" "$TMP/d0i.out"; then r=yes; else r=no; fi
assert_eq "$r" yes 'default: works piped to the shell'

# ── levels 1..4: embedded custom artifact ───────────────────────────────────
for _lvl in 1 2 3 4
do
	$SH_CMD "$PACKER" --pack="$_lvl" --embedded "$TMP/app.sh" \
		> "$TMP/e$_lvl.sh" 2> "$TMP/err"
	assert_eq "$?" 0 "level $_lvl embedded: exits 0"
	assert_eq "$(cat "$TMP/err")" "" "level $_lvl embedded: silent"
	if $SH_CMD -n "$TMP/e$_lvl.sh" 2>/dev/null; then p=yes; else p=no; fi
	assert_eq "$p" yes "level $_lvl embedded: parses"
	$SH_CMD "$TMP/e$_lvl.sh" > "$TMP/e$_lvl.out" 2>&1 || :
	if cmp -s "$TMP/app.ref" "$TMP/e$_lvl.out"; then r=yes; else r=no; fi
	assert_eq "$r" yes "level $_lvl embedded: output identical"
done

# ── run-heavy payload: RLE stage, both rule tables ──────────────────────────
$SH_CMD "$PACKER" --pack=2 --embedded "$TMP/runs.sh" > "$TMP/runs2.sh" 2> "$TMP/err"
assert_eq "$?" 0 'runs: level 2 embedded exits 0'
assert_eq "$(cat "$TMP/err")" "" 'runs: silent'
if grep -q '_shmenu_sed' "$TMP/runs2.sh"; then s=yes; else s=no; fi
assert_eq "$s" yes 'custom: sed decoder present'
if grep -q 'LC_ALL=C sed' "$TMP/runs2.sh"; then s=yes; else s=no; fi
assert_eq "$s" yes 'custom: decode runs under LC_ALL=C'
LC_ALL=C.UTF-8 $SH_CMD "$TMP/runs2.sh" > "$TMP/runs2.out" 2>&1 || :
if cmp -s "$TMP/runs.ref" "$TMP/runs2.out"; then r=yes; else r=no; fi
assert_eq "$r" yes 'runs: output identical under a UTF-8 locale'
$SH_CMD "$PACKER" --pack=2 "$TMP/runs.sh" > "$TMP/runs2d.sh" 2> /dev/null
LC_ALL=C.UTF-8 $SH_CMD "$TMP/runs2d.sh" > "$TMP/runs2d.out" 2>&1 || :
if cmp -s "$TMP/runs.ref" "$TMP/runs2d.out"; then r=yes; else r=no; fi
assert_eq "$r" yes 'runs: default delivery restores the caller locale'
if test "$(_size "$TMP/runs2.sh")" -lt "$(_size "$TMP/runs.sh")"; then c=smaller; else c=not; fi
assert_eq "$c" smaller 'runs: custom pack beats the source'

# ── the keep-smaller rule: no level exceeds level 0 ─────────────────────────
$SH_CMD "$PACKER" --pack=0 --embedded "$TMP/runs.sh" > "$TMP/runs0.sh" 2> /dev/null
$SH_CMD "$PACKER" --pack=0 "$TMP/runs.sh" > "$TMP/runsd0.sh" 2> /dev/null
for _lvl in 1 2 3 4
do
	$SH_CMD "$PACKER" --pack="$_lvl" --embedded "$TMP/runs.sh" > "$TMP/runsE$_lvl.sh" 2> /dev/null
	$SH_CMD "$PACKER" --pack="$_lvl" "$TMP/runs.sh" > "$TMP/runsD$_lvl.sh" 2> /dev/null
	if test "$(_size "$TMP/runsE$_lvl.sh")" -le "$(_size "$TMP/runs0.sh")"; then c=yes; else c=no; fi
	assert_eq "$c" yes "level $_lvl embedded: no larger than level 0"
	if test "$(_size "$TMP/runsD$_lvl.sh")" -le "$(_size "$TMP/runsd0.sh")"; then c=yes; else c=no; fi
	assert_eq "$c" yes "level $_lvl default: no larger than level 0"
done

# ── literal escape bytes with RLE active ───────────────────────────────────
$SH_CMD "$PACKER" --pack=2 --embedded "$TMP/escapes.sh" > "$TMP/esc-e.sh" 2> "$TMP/err"
assert_eq "$?" 0 'escapes: level 2 embedded exits 0'
assert_eq "$(cat "$TMP/err")" "" 'escapes: silent'
$SH_CMD "$TMP/esc-e.sh" > "$TMP/esc-e.out" 2>&1 || :
if cmp -s "$TMP/escapes.ref" "$TMP/esc-e.out"; then r=yes; else r=no; fi
assert_eq "$r" yes 'escapes: embedded output identical'
$SH_CMD "$PACKER" --pack=2 "$TMP/escapes.sh" > "$TMP/esc-d.sh" 2> "$TMP/err"
assert_eq "$?" 0 'escapes: default exits 0'
$SH_CMD "$TMP/esc-d.sh" > "$TMP/esc-d.out" 2>&1 || :
if cmp -s "$TMP/escapes.ref" "$TMP/esc-d.out"; then r=yes; else r=no; fi
assert_eq "$r" yes 'escapes: default output identical'

# ── --ksh93: here-documents valid UTF-8 ─────────────────────────────────────
$SH_CMD "$PACKER" --pack=2 --embedded "$TMP/glyph.sh" > "$TMP/glyph2.sh" 2> "$TMP/err"
assert_eq "$?" 0 'glyph: level 2 embedded exits 0'
assert_eq "$(cat "$TMP/err")" "" 'glyph: silent'
if valid_utf8 "$TMP/glyph2.sh"; then c=valid; else c=invalid; fi
assert_eq "$c" invalid 'glyph: byte-level BPE can leave the artifact invalid'
$SH_CMD "$PACKER" --ksh93 --pack=2 --embedded "$TMP/glyph.sh" \
	> "$TMP/glyph2k.sh" 2> "$TMP/err"
assert_eq "$?" 0 'ksh93: level 2 embedded exits 0'
assert_eq "$(cat "$TMP/err")" "" 'ksh93: silent'
if valid_utf8 "$TMP/glyph2k.sh"; then c=valid; else c=invalid; fi
assert_eq "$c" valid 'ksh93: artifact is valid UTF-8'
$SH_CMD "$TMP/glyph2.sh" > "$TMP/glyph2.out" 2>&1 || :
$SH_CMD "$TMP/glyph2k.sh" > "$TMP/glyph2k.out" 2>&1 || :
if cmp -s "$TMP/glyph.ref" "$TMP/glyph2.out"; then r=yes; else r=no; fi
assert_eq "$r" yes 'glyph: output identical without --ksh93'
if cmp -s "$TMP/glyph.ref" "$TMP/glyph2k.out"; then r=yes; else r=no; fi
assert_eq "$r" yes 'ksh93: output identical'
if $SH_CMD "$PACKER" --help 2>/dev/null | grep -q -- '--ksh93'; then s=yes; else s=no; fi
assert_eq "$s" yes 'ksh93: help lists the flag'

# ── the rule table survives bash's here-document handling ───────────────────
$SH_CMD "$PACKER" --pack=2 --embedded "$TMP/spaces.sh" > "$TMP/spaces2.sh" 2> "$TMP/err"
assert_eq "$?" 0 'spaces: level 2 embedded exits 0'
assert_eq "$(cat "$TMP/err")" "" 'spaces: silent'
$SH_CMD "$TMP/spaces2.sh" > "$TMP/spaces2.out" 2>&1 || :
if cmp -s "$TMP/spaces.ref" "$TMP/spaces2.out"; then r=yes; else r=no; fi
assert_eq "$r" yes 'spaces: output identical (rule table not corrupted)'

# ── determinism ─────────────────────────────────────────────────────────────
$SH_CMD "$PACKER" --pack=2 --embedded "$TMP/runs.sh" > "$TMP/det1.sh" 2> /dev/null
$SH_CMD "$PACKER" --pack=2 --embedded "$TMP/runs.sh" > "$TMP/det2.sh" 2> /dev/null
if cmp -s "$TMP/det1.sh" "$TMP/det2.sh"; then d=yes; else d=no; fi
assert_eq "$d" yes 'determinism: embedded output is stable'
$SH_CMD "$PACKER" --pack=2 "$TMP/runs.sh" > "$TMP/detd1.sh" 2> /dev/null
$SH_CMD "$PACKER" --pack=2 "$TMP/runs.sh" > "$TMP/detd2.sh" 2> /dev/null
if cmp -s "$TMP/detd1.sh" "$TMP/detd2.sh"; then d=yes; else d=no; fi
assert_eq "$d" yes 'determinism: default output is stable'

# ── flag grammar ────────────────────────────────────────────────────────────
_status () {
	if $SH_CMD "$PACKER" "$@" "$TMP/app.sh" > /dev/null 2> "$TMP/ferr"
	then st=0
	else st=$?
	fi
}
_status --pristine --pack=-1
assert_eq "$st" 0 'flags: redundant --pristine --pack=-1 accepted'
_status --pack --pack=1
assert_eq "$st" 0 'flags: redundant --pack --pack=1 accepted'
_status --singularity --pack=4
assert_eq "$st" 0 'flags: redundant --singularity --pack=4 accepted'
_status --pack --pack=2
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" yes 'flags: conflicting levels rejected'
_status --pristine --pack=0
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" yes 'flags: conflicting alias rejected'
_status --ksh93 --pristine
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" yes 'flags: --ksh93 with --pristine rejected'
_status --pack=5
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" yes 'flags: level 5 rejected'
_status --pack=x
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" yes 'flags: non-numeric level rejected'
_status --nonesuch
test "$st" -ne 0 && bad=yes || bad=no
assert_eq "$bad" yes 'flags: unknown option rejected'
if $SH_CMD "$PACKER" "$TMP/app.sh" "$TMP/app.sh" > /dev/null 2>&1
then bad=yes
else bad=no
fi
assert_eq "$bad" no 'flags: two apps rejected'

# --singularity is --pack=4, byte for byte.
$SH_CMD "$PACKER" --singularity --embedded "$TMP/app.sh" > "$TMP/sing.sh" 2> /dev/null
$SH_CMD "$PACKER" --pack=4 --embedded "$TMP/app.sh" > "$TMP/lvl4.sh" 2> /dev/null
if cmp -s "$TMP/sing.sh" "$TMP/lvl4.sh"; then s=yes; else s=no; fi
assert_eq "$s" yes 'flags: --singularity equals --pack=4'

test_summary
