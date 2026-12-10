#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# scripts/pack.sh — emit a size-reduced single-file script on STDOUT.
#
# ONE PIPELINE; THE LEVEL PICKS THE ARTIFACT.
#
#   scripts/pack.sh APP                     # level 0, gzip+RPM delivery
#   scripts/pack.sh --pack APP > app.sh     # level 1, fast preset
#   scripts/pack.sh --pack=3 APP > app.sh   # level 3, refined search
#   scripts/pack.sh --singularity APP       # level 4, exact reference
#   scripts/pack.sh --pristine APP          # level -1, byte-for-byte
#   scripts/pack.sh --pack=0 --embedded APP # level 0, no binary compression
#
# Levels (see plans/packaging-and-droste.md §1b):
#   -1  pristine copy (--pristine / --pack=-1); never compressed
#    0  strip/rename only (no flag / --pack=0)
#    1  fast preset; custom packing (--pack)
#    2  coarse k grid search (--pack=2)
#    3  refined all-k + exact retrains (--pack=3)
#    4  exact, both RLE branches (--pack=4 / --singularity)
# Every level 0+ candidate is compared against level 0, and higher levels pool
# the lower levels' searches, so packing never makes a file bigger.
#
# THE STAGES. Strip -> rename -> [custom pack] -> delivery.
# 1. STRIP. Full-line comments and blank lines are dropped, except inside a
#    here-document body, a multi-line quoted string, or a line continued from
#    the previous one.
# 2. RENAME. Identifiers the script DEFINES (assignment, function, `local`,
#    loop variable, `printf -v`) are replaced by short generated names. Only
#    names that look internal — containing an underscore or ALL-CAPS — are
#    touched: English-looking names double as message text and case labels, and
#    renaming them corrupts output. A member of a ${!PREFIX@} variable family is
#    never renamed (the family is looked up by spelling, e.g. C_*). Shell
#    keywords/builtins, environment names and the TUISH_/DROSTE_/PALETTE_/XDG_
#    prefixes are kept; here-document bodies are data and are copied verbatim.
# 3. CUSTOM PACK (levels 1+). Three stages share 23 inert ASCII C0 codes (never
#    0x80+, which can hang ksh93 under a UTF-8 locale):
#      - word tokens: the most valuable `[A-Za-z_][A-Za-z0-9_]*` tokens;
#      - line-local BPE: byte pairs merged greedily, never across a newline and
#        never touching an escape byte; each merge is a two-symbol rule. Merges
#        may cross a UTF-8 character, so the encoded stream is not necessarily
#        valid UTF-8 (--ksh93 restricts merges to ASCII pairs to prevent that);
#      - hybrid RLE: ASCII space runs use `ESC_S count` (2 B); repeated other
#        character units use `ESC_U length count unit` (3+p B), so UTF-8 glyph
#        and wide-space runs are caught; the length byte stops a token from
#        bleeding into an adjacent identical byte. Units containing newline, an
#        escape byte, or `&` `\` `/` are skipped. A literal escape byte in the
#        payload is written `ESC !` (the marker is outside the count alphabet)
#        and restored by a final pair of sed rules, so RLE is never disabled.
#    RLE units are whole UTF-8 characters (a byte-periodic variant measured
#    identical on the test set). Byte-level BPE may leave the encoded stream
#    invalid UTF-8. Both wrappers force LC_ALL=C while the shell reads the
#    rule/payload here-documents and decodes, then restore the caller's locale
#    before the payload is eval'd: ksh93 93u+m hangs on a here-document with
#    malformed UTF-8 under a UTF-8 locale, and -n does not execute the
#    prologue. The default delivery's outer file is pure ASCII, so `sh -n` and
#    `ksh -n` on it are safe; only `--embedded` artifacts can be invalid, and
#    `ksh -n` on one is the caveat. --ksh93 restricts BPE to ASCII byte pairs,
#    which keeps every high byte part of a whole source character; its
#    artifact is then valid UTF-8 whenever the source is (and the build
#    rejects a source that is not). ksh93 is the only shell that misbehaves.
#    The three-test staged search ranks words->BPE against BPE->words on a
#    stratified sample, then prepends RLE to the winner; level 4 tries both RLE
#    branches. Rule tables are measured and the cheaper of a shipped table and
#    a runtime `printf`-generated table is used, judged per delivery.
# 4. DELIVERY. `--embedded` emits the raw artifact. The default wraps it in a
#    constant 213-byte v4 RPM header + `gzip -9` + base64; the wrapper decodes
#    with `base64 -d | tail -c +214 | gunzip`, or pipes the RPM to `rpm2cpio`
#    on UBI Minimal (which has no gunzip). Level -1 is never compressed.
#
# THE WRAPPER IS A QUOTED HERE-DOCUMENT, not a `sed ... "$0"` extractor, so
# `cat packed.sh | sh` works. The rule table is emitted through a function
# (`_shmenu_rules () { cat <<'…' … }`) rather than a here-document directly in
# `$(...)`: bash 5.2 collapses two adjacent 0x01 bytes in that position, and
# 0x01 is the first BPE token. The ksh `local=typeset` alias is defined before
# the eval because an alias is PARSE-TIME and the eval parses the whole payload
# before running it. The decoded text is eval'd in the caller's shell, so the
# artifact keeps the interpreter its shebang names and its positional
# parameters.
#
# GUARANTEES. The stripped and renamed payloads parse under the interpreter the
# shebang names; every custom candidate is decoded back and compared byte for
# byte; the gzip/RPM round-trip is exact; the artifact is buffered and
# parse-checked; with --ksh93 an --embedded artifact is also checked to be
# well-formed UTF-8. Every byte-oriented pass and check runs under LC_ALL=C; the payload
# itself keeps the caller's locale at run time. stdout is the product and
# success is silent.

set -eu

SELF=${0##*/}
die () { printf '%s: %s\n' "$SELF" "$*" >&2; exit 1; }

# Constant v4 RPM header (213 bytes); see plans/packaging-and-droste.md §1b.
RPM_HDR_B64='7avu2wMAAAAAAXNobWVudS10ZXN0LTEtMQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAUAAAAAAAAAAAAAAAAAAAAAjq3oAQAAAAAAAAABAAAAEAAAAD4AAAAHAAAAAAAAABAAAAA+AAAAB/////AAAAAQjq3oAQAAAAAAAAACAAAAFQAAAD8AAAAHAAAABQAAABAAAARlAAAABgAAAAAAAAABZ3ppcAAAAAA/AAAAB////+AAAAAQ'

LEVEL=0
LEVEL_SET=0
EMBEDDED=0
KSH93=0
APP=''

usage () {
	cat <<'EOF'
usage: pack.sh [OPTIONS] APP

Emit a size-reduced single-file script on stdout. Silent on success.

  --pristine, --pack=-1   byte-for-byte copy; never compressed
  --pack=0                strip and rename only (also the default)
  --pack                  level 1, fast preset (alias for --pack=1)
  --pack=N                level 2, 3 or 4
  --singularity           level 4, the exact reference (alias for --pack=4)
  --embedded              no binary compression: emit the raw artifact
  --ksh93                 keep here-documents valid UTF-8 (ksh93 -n safe)
  -h, --help              this text

Redundant level aliases are allowed; conflicting levels are an error.
EOF
}

set_level () {
	case $1 in
		-1|0|1|2|3|4) ;;
		*) die "invalid pack level: $1" ;;
	esac
	if test "$LEVEL_SET" -eq 1 && test "$LEVEL" -ne "$1"
	then
		die "conflicting pack levels: $LEVEL and $1"
	fi
	LEVEL=$1
	LEVEL_SET=1
}

while test $# -gt 0
do
	case $1 in
		--pack)        set_level 1; shift ;;
		--pack=*)      set_level "${1#--pack=}"; shift ;;
		--pristine)    set_level -1; shift ;;
		--singularity) set_level 4; shift ;;
		--embedded)    EMBEDDED=1; shift ;;
		--ksh93)       KSH93=1; shift ;;
		-h|--help)     usage; exit 0 ;;
		-*)            die "unknown option: $1" ;;
		*)             test -z "$APP" || die 'only one app may be packed'
		               APP=$1; shift ;;
	esac
done
test -n "$APP" || die 'usage: pack.sh [OPTIONS] APP'
test -r "$APP" || die "cannot read app: $APP"
if test "$KSH93" -eq 1 && test "$LEVEL" -eq -1
then
	die '--ksh93 conflicts with --pristine: a pristine copy is not repacked'
fi

if test "$LEVEL" -eq -1
then
	cat "$APP"
	exit 0
fi

TMP=$(mktemp -d) || die 'could not create a temporary directory'
cleanup () { rm -rf "$TMP"; }
trap cleanup EXIT INT TERM HUP

# ── 1. Strip ────────────────────────────────────────────────────────────────
cat > "$TMP/strip.awk" <<'AWK'
# Drop full-line comments and blank lines outside here-documents, multi-line
# quotes, and continued lines. Everything else is printed verbatim.
BEGIN { sq = 0; dq = 0; hd = ""; htabs = 0; cont = 0 }
{
	if (NR == 1 && substr($0, 1, 2) == "#!") { print; cont = 0; next }
	if (hd != "") {
		cmp = $0
		if (htabs) sub(/^[\t]+/, "", cmp)
		print
		if (cmp == hd) { hd = ""; htabs = 0 }
		cont = 0
		next
	}
	if (!sq && !dq) {
		if (cont) {
			print
			if ($0 ~ /^[ \t]*#/) { cont = (substr($0, length($0), 1) == "\\") }
			else scan($0)
			next
		}
		if ($0 ~ /^[ \t]*$/) { cont = 0; next }
		if ($0 ~ /^[ \t]*#/) { cont = 0; next }
	}
	print
	scan($0)
}
function scan(s,   i, n, c, d, e, q, esc) {
	n = length(s)
	cont = 0
	esc = 0
	for (i = 1; i <= n; i++) {
		c = substr(s, i, 1)
		if (sq) { if (c == "'") sq = 0; continue }
		if (esc) { esc = 0; continue }
		if (c == "\\") { esc = 1; if (i == n) cont = 1; continue }
		if (dq) { if (c == "\"") dq = 0; continue }
		if (c == "'") { sq = 1; continue }
		if (c == "\"") { dq = 1; continue }
		if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t;&|()]/)) {
			cont = (substr(s, length(s), 1) == "\\")
			return
		}
		if (c == "<" && substr(s, i + 1, 1) == "<") {
			if (substr(s, i + 2, 1) == "<") { i += 2; continue }
			d = i + 2; htabs = 0
			if (substr(s, d, 1) == "-") { htabs = 1; d++ }
			while (substr(s, d, 1) == " " || substr(s, d, 1) == "\t") d++
			if (substr(s, d, 1) == "'" || substr(s, d, 1) == "\"") {
				q = substr(s, d, 1); d++
				e = index(substr(s, d), q)
				if (e == 0) { hd = substr(s, d); i = n; continue }
				hd = substr(s, d, e - 1); i = d + e - 1; continue
			}
			if (substr(s, d, 1) == "\\") d++
			e = d
			while (substr(s, e, 1) ~ /^[A-Za-z0-9_]$/) e++
			hd = substr(s, d, e - d)
			i = e - 1
			continue
		}
	}
}
AWK
LC_ALL=C awk -f "$TMP/strip.awk" "$APP" > "$TMP/payload"
test -s "$TMP/payload" || die 'the stripped payload is empty'

# ── 2. Rename ───────────────────────────────────────────────────────────────
cat > "$TMP/rename.awk" <<'AWK'
# Rename identifiers the script defines. Here-document bodies are data and are
# never touched; everything else (including single-line quoted strings, where
# trap actions and eval probes live) is renamed word by word.
BEGIN {
	keep = "TUISH_ DROSTE_ PALETTE_ XDG_ LC_ KANIBAKO_ NO_COLOR COLUMNS LINES TERM HOME PATH USER SHELL PWD OLDPWD IFS PPID EUID UID LANG RANDOM SECONDS"
	nk = split(keep, K, " ")
	for (i = 1; i <= nk; i++) keepw[K[i]] = 1
	res = "if then else elif fi for while until do done case esac in function return local eval export readonly unset set shift trap break continue read cd echo printf test true false exit command type exec ulimit umask wait kill sleep cat cp mv rm mkdir chmod ln grep sed cut tr awk sort uniq head tail fold date base64 dd tput stty id uname"
	nr = split(res, R, " ")
	for (i = 1; i <= nr; i++) reserved[R[i]] = 1
	hd = ""
}
{ L[NR] = $0 }
END {
	hd = ""; ht = 0
	for (i = 1; i <= NR; i++) {
		s = L[i]
		if (hd != "") { if (hd_match(s)) { hd = ""; ht = 0 } continue }
		t = s
		while (match(t, /[A-Za-z_][A-Za-z0-9_]*/)) {
			w = substr(t, RSTART, RLENGTH)
			cnt[w]++
			t = substr(t, RSTART + RLENGTH)
		}
		if (match(s, /^[ \t]*[A-Za-z_][A-Za-z0-9_]*=/)) {
			w = substr(s, RSTART, RLENGTH); sub(/^[ \t]*/, "", w); sub(/=.*/, "", w); def[w] = 1
		}
		if (match(s, /^[ \t]*[A-Za-z_][A-Za-z0-9_]*[ \t]*\(\)/)) {
			w = substr(s, RSTART, RLENGTH); sub(/^[ \t]*/, "", w); sub(/[ \t]*\(\)/, "", w); def[w] = 1
		}
		u = s
		while (match(u, /(^|[ \t;&|])local[ \t]+[^;&]+/)) {
			seg = substr(u, RSTART, RLENGTH); sub(/^.*local[ \t]+/, "", seg)
			nd = split(seg, A, /[ \t]+/)
			for (j = 1; j <= nd; j++) { w = A[j]; sub(/=.*/, "", w); if (w ~ /^[A-Za-z_][A-Za-z0-9_]*$/) def[w] = 1 }
			u = substr(u, RSTART + RLENGTH)
		}
		u = s
		while (match(u, /(^|[ \t;&])for[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]+in/)) {
			seg = substr(u, RSTART, RLENGTH); sub(/^.*for[ \t]+/, "", seg); sub(/[ \t]+in$/, "", seg); def[seg] = 1
			u = substr(u, RSTART + RLENGTH)
		}
		u = s
		while (match(u, /printf[ \t]+-v[ \t]+[A-Za-z_][A-Za-z0-9_]*/)) {
			seg = substr(u, RSTART, RLENGTH); sub(/^.*[ \t]/, "", seg); def[seg] = 1
			u = substr(u, RSTART + RLENGTH)
		}
		u = s
		while (match(u, /\$\{![A-Za-z_][A-Za-z0-9_]*[@*]\}/)) {
			seg = substr(u, RSTART, RLENGTH)
			sub(/^\$\{!/, "", seg); sub(/[@*]\}$/, "", seg)
			fam[seg] = 1
			u = substr(u, RSTART + RLENGTH)
		}
		d = find_hd(s)
		if (d != "") { hd = d; ht = hdtabs }
	}
	k = 0
	for (w in def) {
		if (w in reserved) continue
		if (length(w) < 4) continue
		if (cnt[w] < 3) continue
		if (keepw[w] || w ~ /^(TUISH_|DROSTE_|PALETTE_|XDG_|LC_|KANIBAKO_)/) continue
		# Only names that look internal: they contain an underscore or are
		# ALL-CAPS constants. English-looking names are the ones that double as
		# message text and case labels, and renaming those corrupts output.
		if (!index(w, "_") && w !~ /^[A-Z][A-Z0-9]*$/) continue
		# Never rename a member of a ${!PREFIX@} variable family: the prefix
		# expansion looks names up by spelling (the C_* colour blanks).
		skip = 0
		for (f in fam) if (index(w, f) == 1) skip = 1
		if (skip) continue
		g = cnt[w] * (length(w) - 2) - (length(w) + 4)
		if (g <= 0) continue
		k++; cand[k] = w; gain[k] = g
	}
	for (i = 2; i <= k; i++) {
		a = cand[i]; b = gain[i]; j = i - 1
		while (j >= 1 && gain[j] < b) { cand[j + 1] = cand[j]; gain[j + 1] = gain[j]; j-- }
		cand[j + 1] = a; gain[j + 1] = b
	}
	p = 0
	for (c1 = 97; c1 <= 122 && p < k; c1++)
		for (c2 = 97; c2 <= 122 && p < k; c2++) {
			w = sprintf("%c%c", c1, c2)
			if ((w in cnt) || (w in reserved) || (w in def)) continue
			p++; pool[p] = w
		}
	if (p < k)
		for (c1 = 97; c1 <= 122 && p < k; c1++)
			for (c2 = 97; c2 <= 122 && p < k; c2++)
				for (c3 = 97; c3 <= 122 && p < k; c3++) {
					w = sprintf("%c%c%c", c1, c2, c3)
					if ((w in cnt) || (w in reserved) || (w in def)) continue
					p++; pool[p] = w
				}
	if (p < k) k = p
	for (i = 1; i <= k; i++) map[cand[i]] = pool[i]
	hd = ""; ht = 0
	for (i = 1; i <= NR; i++) {
		s = L[i]
		if (hd != "") { print s; if (hd_match(s)) { hd = ""; ht = 0 } continue }
		print reword(s)
		d = find_hd(s)
		if (d != "") { hd = d; ht = hdtabs }
	}
	print k > stats
}
function hd_match(s) { c = s; if (ht) sub(/^[\t]+/, "", c); return c == hd }
function reword(s,   out, t, w) {
	out = ""; t = s
	while (match(t, /[A-Za-z_][A-Za-z0-9_]*/)) {
		w = substr(t, RSTART, RLENGTH)
		out = out substr(t, 1, RSTART - 1) ((w in map) ? map[w] : w)
		t = substr(t, RSTART + RLENGTH)
	}
	return out t
}
function find_hd(s,   i, n, c, q, d, e, sq, dq, esc) {
	hdtabs = 0
	n = length(s); sq = 0; dq = 0; esc = 0
	for (i = 1; i <= n; i++) {
		c = substr(s, i, 1)
		if (sq) { if (c == "'") sq = 0; continue }
		if (esc) { esc = 0; continue }
		if (c == "\\") { esc = 1; continue }
		if (dq) { if (c == "\"") dq = 0; continue }
		if (c == "'") { sq = 1; continue }
		if (c == "\"") { dq = 1; continue }
		if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t;&|()]/)) return ""
		if (c == "<" && substr(s, i + 1, 1) == "<") {
			if (substr(s, i + 2, 1) == "<") { i += 2; continue }
			d = i + 2
			if (substr(s, d, 1) == "-") { hdtabs = 1; d++ }
			while (substr(s, d, 1) == " " || substr(s, d, 1) == "\t") d++
			if (substr(s, d, 1) == "'" || substr(s, d, 1) == "\"") {
				q = substr(s, d, 1); d++; e = index(substr(s, d), q)
				if (e == 0) return substr(s, d)
				return substr(s, d, e - 1)
			}
			if (substr(s, d, 1) == "\\") d++
			e = d
			while (substr(s, e, 1) ~ /^[A-Za-z0-9_]$/) e++
			return substr(s, d, e - d)
		}
	}
	return ""
}
AWK
LC_ALL=C awk -v stats="$TMP/renames" -f "$TMP/rename.awk" "$TMP/payload" > "$TMP/renamed"
_nren=$(cat "$TMP/renames" 2>/dev/null || printf 0)

# ── Interpreter from the shebang ────────────────────────────────────────────
IFS= read -r _first < "$APP" || _first=''
case $_first in
	'#!'*) _intr=${_first##* } ;;
	*)     _intr=sh ;;
esac
case $_intr in
	*/sh|*/bash|*/dash|*/ksh|*/mksh|*/zsh|*/ash) _intr=${_intr##*/} ;;
esac
case $_intr in
	sh|bash|dash|ksh|mksh|zsh|ash) ;;
	*) _intr=sh ;;
esac
command -v "$_intr" >/dev/null 2>&1 || _intr=sh
case $_first in
	'#!'*) SHEBANG=$_first ;;
	*)     SHEBANG='#!/bin/sh' ;;
esac
ORIG_BYTES=$(wc -c < "$APP")

LC_ALL=C "$_intr" -n "$TMP/payload" || die "the stripped payload does not parse under $_intr"
LC_ALL=C "$_intr" -n "$TMP/renamed" || die "the renamed payload does not parse under $_intr"

# ── Shared artifact builders ────────────────────────────────────────────────
# RPM header, once.
printf '%s' "$RPM_HDR_B64" | base64 -d > "$TMP/rpm.hdr"
test "$(wc -c < "$TMP/rpm.hdr")" -eq 213 || die 'internal: the RPM header is not 213 bytes'

# build_embedded ENC RULES RLEFLAG TABLE OUT PROV
#   RLEFLAG 1 means the payload uses RLE tokens; TABLE is ship or gen.
#   _rlepref names this search's RLE table files.
build_embedded () {
	_enc=$1 _rules=$2 _rlef=$3 _tbl=$4 _out=$5 _prov=$6
	_pd='__SHMENU_PAYLOAD__'
	while LC_ALL=C grep -Fqx "$_pd" "$_enc"
	do
		_pd="${_pd}_"
	done
	{
		printf '%s\n' "$SHEBANG"
		printf '# packed by shmenu scripts/pack.sh: %s bytes (%s)\n' "$ORIG_BYTES" "$_prov"
		printf '%s\n' 'case ${KSH_VERSION:-} in *"Version AJM"*) alias local=typeset 2>/dev/null || : ;; esac'
		# ksh93u+m under a UTF-8 locale can crash or hang on a heredoc that
		# holds the encoded stream; parse and decode under C, and restore the
		# caller's locale before the payload runs. If a default-delivery
		# wrapper eval'd us, it saved the caller's locale in _SHMENU_*.
		printf '%s\n' '_shmenu_lc=${LC_ALL-}'
		printf '%s\n' 'case ${LC_ALL+x} in x) _shmenu_lcs=1 ;; *) _shmenu_lcs=0 ;; esac'
		printf '%s\n' 'LC_ALL=C; export LC_ALL'
		printf '_shmenu_rules () { cat <<%s%s%s\n' "'" '__SHMENU_SED__' "'"
		cat "$_rules"
		if test "$_rlef" -eq 1
		then
			if test "$_tbl" = gen
			then cat "$_rlepref.rlegen.sed"
			else cat "$_rlepref.rleship.sed"
			fi
		fi
		printf '%s\n' '__SHMENU_SED__'
		printf '}\n'
		printf '_shmenu_sed=$(_shmenu_rules)\n'
		printf 'unset -f _shmenu_rules\n'
		if test "$_rlef" -eq 1 && test "$_tbl" = gen && test -s "$_rlepref.rlegen.sh"
		then
			cat "$_rlepref.rlegen.sh"
			printf '_shmenu_sed="$_shmenu_sed\n$(_shmenu_rle)"\n'
		fi
		printf '_shmenu_p=$(cat <<%s%s%s | LC_ALL=C sed -e "$_shmenu_sed"\n' "'" "$_pd" "'"
		cat "$_enc"
		printf '%s\n' "$_pd"
		printf ')\n'
		printf '%s\n' 'if test "${_SHMENU_LCS+x}" = x'
		printf '%s\n' 'then _shmenu_lcs=$_SHMENU_LCS; _shmenu_lc=$_SHMENU_LC'
		printf '%s\n' '     unset _SHMENU_LCS _SHMENU_LC'
		printf '%s\n' 'fi'
		printf '%s\n' 'if test "$_shmenu_lcs" -eq 1'
		printf '%s\n' 'then LC_ALL=$_shmenu_lc; export LC_ALL'
		printf '%s\n' 'else unset LC_ALL'
		printf '%s\n' 'fi'
		printf '%s\n' 'unset _shmenu_lc _shmenu_lcs'
		printf '%s\n' 'eval "$_shmenu_p"'
		printf 'exit $?\n'
	} > "$_out"
}

# check_embedded ENC RULES RLEFLAG TABLE
# Decode the candidate and require the original renamed payload back.
check_embedded () {
	_enc=$1 _rules=$2 _rlef=$3 _tbl=$4
	_pd='__SHMENU_PAYLOAD__'
	while LC_ALL=C grep -Fqx "$_pd" "$_enc"
	do
		_pd="${_pd}_"
	done
	{
		printf '%s\n' 'LC_ALL=C; export LC_ALL'
		printf '_shmenu_rules () { cat <<%s%s%s\n' "'" '__SHMENU_SED__' "'"
		cat "$_rules"
		if test "$_rlef" -eq 1
		then
			if test "$_tbl" = gen
			then cat "$_rlepref.rlegen.sed"
			else cat "$_rlepref.rleship.sed"
			fi
		fi
		printf '%s\n' '__SHMENU_SED__'
		printf '}\n'
		printf '_shmenu_sed=$(_shmenu_rules)\n'
		printf 'unset -f _shmenu_rules\n'
		if test "$_rlef" -eq 1 && test "$_tbl" = gen && test -s "$_rlepref.rlegen.sh"
		then
			cat "$_rlepref.rlegen.sh"
			printf '_shmenu_sed="$_shmenu_sed\n$(_shmenu_rle)"\n'
		fi
		printf 'cat <<%s%s%s | LC_ALL=C sed -e "$_shmenu_sed"\n' "'" "$_pd" "'"
		cat "$_enc"
		printf '%s\n' "$_pd"
	} > "$TMP/check.sh"
	if ! LC_ALL=C sh "$TMP/check.sh" > "$TMP/check.out" 2> "$TMP/check.err"
	then
		cat "$TMP/check.err" >&2
		die "the custom decoder failed on $5"
	fi
	cmp -s "$TMP/check.out" "$TMP/renamed" || die "the custom decoder is not byte-exact on $5"
}

# build_default INNER PROV OUT
# build_default INNER PROV OUT KIND
#   KIND=artifact when INNER is a custom packed artifact: it is parsed under
#   LC_ALL=C (ksh93's heredoc reader can hang on the encoded stream under a
#   UTF-8 locale) and given the caller's locale in _SHMENU_* to restore.
#   KIND=raw emits the current wrapper, which needs no locale handling: its
#   here-document is base64 and the decompressed script is eval'd as a string.
build_default () {
	_inner=$1 _prov=$2 _out=$3 _kind=${4:-raw}
	gzip -9 -n -c "$_inner" > "$TMP/gz"
	cat "$TMP/rpm.hdr" "$TMP/gz" > "$TMP/rpm"
	base64 < "$TMP/rpm" | tr -d '\n' | fold -w 76 > "$TMP/b64"
	{
		printf '%s\n' "$SHEBANG"
		printf '# packed by shmenu scripts/pack.sh: %s bytes (%s, gzip+rpm)\n' "$ORIG_BYTES" "$_prov"
		printf '%s\n' 'case ${KSH_VERSION:-} in *"Version AJM"*) alias local=typeset 2>/dev/null || : ;; esac'
		if test "$_kind" = artifact
		then
			printf '%s\n' 'case ${LC_ALL+x} in x) _SHMENU_LCS=1; _SHMENU_LC=$LC_ALL ;; *) _SHMENU_LCS=0; _SHMENU_LC= ;; esac'
			printf '%s\n' 'export _SHMENU_LCS _SHMENU_LC'
			printf '%s\n' 'LC_ALL=C; export LC_ALL'
		fi
		printf "_shmenu_dec () { base64 -d <<'%s'\n" '__SHMENU_B64__'
		cat "$TMP/b64"
		printf '\n'
		printf '%s\n' '__SHMENU_B64__'
		printf '}\n'
		printf '%s\n' 'if command -v gunzip >/dev/null 2>&1'
		printf '%s\n' 'then eval "$(_shmenu_dec | tail -c +214 | gunzip)"'
		printf '%s\n' 'elif command -v rpm2cpio >/dev/null 2>&1'
		printf '%s\n' 'then eval "$(_shmenu_dec | rpm2cpio 2>/dev/null)"'
		printf '%s\n' "else printf '%s\\n' 'packed: gunzip or rpm2cpio required' >&2; exit 1"
		printf '%s\n' 'fi'
		printf '%s\n' 'exit $?'
	} > "$_out"
	# gzip/RPM round-trip, byte for byte.
	base64 -d < "$TMP/b64" | tail -c +214 | gunzip > "$TMP/gz.out" \
		|| die 'the gzip payload does not decompress'
	cmp -s "$TMP/gz.out" "$_inner" || die 'the gzip payload round-trip is not exact'
}

# best_consider PATH: keep the smallest artifact.
_best=''
_bestsize=0
best_consider () {
	_sz=$(wc -c < "$1")
	if test -z "$_best" || test "$_sz" -lt "$_bestsize"
	then
		_best=$1
		_bestsize=$_sz
	fi
}

parse_check () {
	LC_ALL=C "$_intr" -n "$1" || die "the artifact does not parse under $_intr"
}

# check_utf8 FILE: fail unless every line is well-formed UTF-8. This is the
# --ksh93 precondition: ksh93 93u+m hangs on a here-document that holds
# malformed UTF-8 under a UTF-8 locale, and -n cannot run a prologue.
check_utf8 () {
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

# ── Level 0 ─────────────────────────────────────────────────────────────────
if test "$LEVEL" -eq 0
then
	if test "$EMBEDDED" -eq 1
	then
		if test "$KSH93" -eq 1
		then
			check_utf8 "$TMP/renamed" \
				|| die '--ksh93: the source is not valid UTF-8; cannot make it safe'
		fi
		cat "$TMP/renamed"
		exit 0
	fi
	build_default "$TMP/renamed" 'lvl=0' "$TMP/art0" raw
	parse_check "$TMP/art0"
	cat "$TMP/art0"
	exit 0
fi

# ── Levels 1..4: the search ─────────────────────────────────────────────────
# Higher levels pool every lower level's search, so a higher level's chosen
# artifact is never worse than a lower one's for the same delivery.
ALLK='0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23'
level_params () {
	case $1 in
		1) SAMPLE=16384
		   GRID='0 2 4 5 6 8 12 16 20 23'
		   EXACT=0; RLEMODE=1 ;;
		2) SAMPLE=65536
		   GRID='0 2 4 5 6 8 12 16 20 22 23'
		   EXACT=0; RLEMODE=1 ;;
		3) SAMPLE=65536
		   GRID=$ALLK
		   EXACT=1; RLEMODE=1 ;;
		4) SAMPLE=65536
		   GRID=$ALLK
		   EXACT=1; RLEMODE=2 ;;
		*) die "internal: bad search level $1" ;;
	esac
}

cat > "$TMP/search.awk" <<'SEARCH_AWK'
# packer search core
#
# Invoke: LC_ALL=C awk -v src=FILE -v sample=N -v grid="..." -v modes="WB BW" \
#              -v rlemode=0|1|2 -v exact=0|1 -v outprefix=PREFIX -f search.awk
#
# Writes:
#   PREFIX.meta           one line per candidate: order k rleflag nm size
#   PREFIX.<i>.enc        encoded payload (i = 1..n)
#   PREFIX.<i>.rules      word/BPE reverse sed rules (decode order)
#   PREFIX.rleship.sed    all RLE rules, shipped
#   PREFIX.rlegen.sed     RLE rules still shipped in the generated variant
#   PREFIX.rlegen.sh      shell function generating the rest (empty if none)
#   PREFIX.n              number of candidates

BEGIN {
	ESC_S = "\177"
	ESC_U = "\007"
	LF = "\n"
	ESC_M = "\041"      # literal-escape marker; outside the count alphabet
	ESC_LIT = 0         # set when the payload contains a literal escape byte
	WRAP = 400
	APPEND = "_shmenu_sed=\"$_shmenu_sed" LF "$(_shmenu_rle)\"" LF

	nc = 0
	for (v = 1; v <= 31; v++) {
		if (v == 7 || v == 8 || v == 9 || v == 10 || v == 11 ||
		    v == 12 || v == 13 || v == 27) continue
		CODE[nc] = v
		nc++
	}

	# UTF-8 byte classes, used to keep RLE units whole characters. BPE is
	# byte-level (a merge may split a character, so the encoded stream can be
	# invalid UTF-8); the wrappers force LC_ALL=C for the shell's here-document
	# parse, which is what makes that safe.
	for (v = 128; v < 256; v++) {
		_b = sprintf("%c", v)
		HIGH[_b] = 1
		if (v < 192) CONT[_b] = 1
		else if (v < 224) L2[_b] = 1
		else if (v < 240) L3[_b] = 1
		else if (v < 248) L4[_b] = 1
	}

	s = ""
	while ((getline line < src) > 0) s = s line "\n"
	close(src)
	DATA = s
	RLE_STREAM = ""

	nb = 0                      # branches: (order, rleflag)
	eval_base(DATA, 0)
	if (rlemode > 0 && rle_encode(DATA)) {
		if (rlemode == 2) eval_base(RLE_STREAM, 1)
		else eval_winner_order(RLE_STREAM, 1)
	}
	if (exact) exact_pass()
	emit_all()
	exit 0
}

# ── helpers ─────────────────────────────────────────────────────────────────

function byte(v) { return sprintf("%c", v) }

# ERE-escape one byte so it can be used as a pattern.
function esc_re(c) {
	if (index("\\^$.[]|()*+?{}", c)) return "\\" c
	return c
}

function replace_lit(s, from, to) {
	gsub(from, to, s)
	return s
}

function apply_pair(s, a, b, code) {
	gsub(esc_re(a) esc_re(b), code, s)
	return s
}

function wcount(s,   rest, t) {
	split("", WC)
	rest = s
	while (match(rest, /[A-Za-z_][A-Za-z0-9_]{2,}/)) {
		t = substr(rest, RSTART, RLENGTH)
		WC[t]++
		rest = substr(rest, RSTART + RLENGTH)
	}
}

function wselect(   t, n, i, j, a, L) {
	split("", WT); split("", _sc)
	n = 0
	for (t in WC) {
		L = length(t)
		_sc[t] = WC[t] * (L - 1) - (7 + L)
		if (_sc[t] > 0) { n++; WT[n] = t }
	}
	for (i = 2; i <= n; i++) {
		a = WT[i]; j = i - 1
		while (j >= 1 && (_sc[WT[j]] < _sc[a] ||
		       (_sc[WT[j]] == _sc[a] && WT[j] > a))) {
			WT[j + 1] = WT[j]; j--
		}
		WT[j + 1] = a
	}
	return n
}

function wapply(s, k, codeoff,   nuse, i, j, a, out, ord) {
	nuse = (k < WSEL_N) ? k : WSEL_N
	for (i = 1; i <= nuse; i++) ord[i] = i
	for (i = 2; i <= nuse; i++) {
		a = ord[i]; j = i - 1
		while (j >= 1 && (length(WT[ord[j]]) < length(WT[a]) ||
		       (length(WT[ord[j]]) == length(WT[a]) && WT[ord[j]] > WT[a]))) {
			ord[j + 1] = ord[j]; j--
		}
		ord[j + 1] = a
	}
	out = s
	for (i = 1; i <= nuse; i++) {
		j = ord[i]
		out = replace_lit(out, WT[j], byte(CODE[codeoff + j - 1]))
	}
	return out
}

function wrule_bytes(k,   nuse, i, n) {
	nuse = (k < WSEL_N) ? k : WSEL_N
	n = 0
	for (i = 1; i <= nuse; i++) n += 7 + length(WT[i])
	return n
}

# ── BPE ─────────────────────────────────────────────────────────────────────

function bpe_train(sample, m, codeoff,   syms, iter, n, i, c, prev, key,
                   best, bestn, a, b, code) {
	split("", _bc)
	syms = sample
	BN = 0
	for (iter = 0; iter < m; iter++) {
		split("", _bc)
		n = length(syms); prev = ""
		for (i = 1; i <= n; i++) {
			c = substr(syms, i, 1)
			if (prev != "") {
				if (prev != LF && c != LF &&
				    prev != ESC_S && c != ESC_S &&
				    prev != ESC_U && c != ESC_U &&
				    (asciibpe + 0 == 0 || (!HIGH[prev] && !HIGH[c])))
					_bc[prev c]++
			}
			prev = c
		}
		best = ""; bestn = 0
		for (key in _bc) {
			if (_bc[key] > bestn ||
			    (_bc[key] == bestn && (best == "" || key < best))) {
				best = key; bestn = _bc[key]
			}
		}
		if (best == "" || bestn < 2) break
		a = substr(best, 1, 1); b = substr(best, 2, 1)
		code = CODE[codeoff + iter]
		syms = apply_pair(syms, a, b, byte(code))
		BL[iter] = a; BR[iter] = b; BC[iter] = code
		BN = iter + 1
	}
	return BN
}

function bpe_apply(s, n,   i) {
	for (i = 0; i < n; i++)
		s = apply_pair(s, BL[i], BR[i], byte(BC[i]))
	return s
}

function brule_bytes(n,   i, e, key) {
	r = 0
	for (i = 0; i < n; i++) {
		key = BL[i] BR[i]
		e = 0
		if (index(key, "&")) e++
		if (index(key, "\\")) e++
		if (index(key, "/")) e++
		r += 9 + e
	}
	return r
}

# ── sampling ────────────────────────────────────────────────────────────────

function sample_of(s, want,   n, arr, cnt, step, i, out) {
	if (length(s) <= want) return s
	cnt = split(s, arr, LF)
	if (cnt < 4) return substr(s, 1, want)
	step = int(cnt / (want / 40.0))
	if (step < 1) step = 1
	out = arr[1]
	for (i = 2; i <= cnt; i++)
		if ((i - 1) % step == 0) out = out LF arr[i]
	return out
}

# ── RLE ─────────────────────────────────────────────────────────────────────

function badunit(u) {
	if (index(u, LF) || index(u, ESC_S) || index(u, ESC_U)) return 1
	if (index(u, "&") || index(u, "\\") || index(u, "/")) return 1
	return 0
}

# Length of the UTF-8 character starting at i, or 0 if i is a continuation
# byte, and 1 for an invalid or truncated sequence (copied byte for byte).
function uclen(s, i, n,   c, L, k) {
	c = substr(s, i, 1)
	if (!(c in HIGH)) return 1
	if (c in CONT) return 0
	if (c in L2) L = 2
	else if (c in L3) L = 3
	else if (c in L4) L = 4
	else return 1
	if (i + L - 1 > n) return 1
	for (k = 1; k < L; k++)
		if (!(substr(s, i + k, 1) in CONT)) return 1
	return L
}

function cntbyte(n) { return sprintf("%c", n + 32) }

# Explicit tokens carry their unit length ('1'..'4') so a following byte that
# extends the unit cannot make a longer rule match a shorter token.
function lenbyte(p) { return sprintf("%c", 48 + p) }

function rle_encode(s,   n, i, p, bestp, bestn, bestnet, unit, j, run, net,
                    out, key, cl, s2, c, lit) {
	# Literal escape bytes become ESC<marker>; a final pair of rules restores
	# them after every token rule has run. The marker is '!' (33), which is
	# outside the count alphabet (34..96) and the length bytes ('1'..'4').
	lit = 0
	if (index(s, ESC_S) > 0 || index(s, ESC_U) > 0) {
		s2 = ""
		for (i = 1; i <= length(s); i++) {
			c = substr(s, i, 1)
			if (c == ESC_S || c == ESC_U) { s2 = s2 c ESC_M; lit = 1 }
			else s2 = s2 c
		}
		s = s2
	}
	n = length(s); out = ""; i = 1
	split("", SP_USED); split("", XP_MAP); XPN = 0
	while (i <= n) {
		cl = uclen(s, i, n)
		if (cl == 0) { out = out substr(s, i, 1); i++; continue }
		if (cl > 1) {
			# A whole character is the only legal non-ASCII unit.
			unit = substr(s, i, cl)
			if (badunit(unit)) { out = out unit; i += cl; continue }
			run = 0; j = i
			while (j + cl - 1 <= n && substr(s, j, cl) == unit) {
				run++; j += cl
			}
			if (run > 64) run = 64
			if (run * cl <= cl + 3) { out = out unit; i += cl; continue }
			out = out ESC_U lenbyte(cl) cntbyte(run) unit
			key = unit SUBSEP run
			if (!(key in XP_MAP)) {
				XPN++
				XP_U[XPN] = unit; XP_N[XPN] = run; XP_MAP[key] = XPN
			}
			i += run * cl
			continue
		}
		bestp = 0; bestn = 0; bestnet = 0
		for (p = 1; p <= 4 && i + p - 1 <= n; p++) {
			unit = substr(s, i, p)
			if (badunit(unit)) continue
			# ASCII runs only; never pull in a byte of a multibyte char.
			hit = 0
			for (j = 1; j <= p; j++)
				if (substr(unit, j, 1) in HIGH) hit = 1
			if (hit) continue
			run = 0; j = i
			while (j + p - 1 <= n && substr(s, j, p) == unit) {
				run++; j += p
			}
			if (run > 64) run = 64
			if (p == 1 && unit == " ") {
				if (run < 3) continue
				net = run - 2
			} else {
				if (run * p <= p + 3) continue
				net = run * p - (p + 3)
			}
			if (net > bestnet) { bestp = p; bestn = run; bestnet = net }
		}
		if (bestp == 0) { out = out substr(s, i, 1); i++; continue }
		unit = substr(s, i, bestp)
		if (bestp == 1 && unit == " ") {
			out = out ESC_S cntbyte(bestn)
			SP_USED[bestn] = 1
		} else {
			out = out ESC_U lenbyte(bestp) cntbyte(bestn) unit
			key = unit SUBSEP bestn
			if (!(key in XP_MAP)) {
				XPN++
				XP_U[XPN] = unit; XP_N[XPN] = bestn; XP_MAP[key] = XPN
			}
		}
		i += bestn * bestp
	}
	if (length(SP_USED) == 0 && XPN == 0) return 0
	RLE_STREAM = out
	ESC_LIT = lit
	tables_init()
	return 1
}

# ── RLE tables ──────────────────────────────────────────────────────────────

function esc_pat(u,   i, c, out, n) {
	out = ""; n = length(u)
	for (i = 1; i <= n; i++) {
		c = substr(u, i, 1)
		if (index(".^$*[]\\/", c)) out = out "\\"
		out = out c
	}
	return out
}

function rep(u, n,   i, out) {
	n = n + 0
	out = ""
	for (i = 0; i < n; i++) out = out u
	return out
}

function neesc(n) {
	n = n + 0
	return (n == 4 || n == 10 || n == 14 || n == 15 ||
	        n == 59 || n == 60 || n == 61 || n == 62) ? 1 : 0
}

function isplain(u,   i, c) {
	for (i = 1; i <= length(u); i++) {
		c = substr(u, i, 1)
		if (index(".^$*[]\\/&=", c)) return 0
	}
	return 1
}

function xp_order(   i, j, a) {
	for (i = 1; i <= XPN; i++) XO[i] = i
	for (i = 2; i <= XPN; i++) {
		a = XO[i]; j = i - 1
		while (j >= 1 && (length(XP_U[XO[j]]) < length(XP_U[a]) ||
		       (length(XP_U[XO[j]]) == length(XP_U[a]) &&
		        XP_U[XO[j]] > XP_U[a]))) {
			XO[j + 1] = XO[j]; j--
		}
		XO[j + 1] = a
	}
}

function space_ship_sed(   n, out, i, j, x, ca, nc) {
	nc = 0
	for (n in SP_USED) { nc++; ca[nc] = n }
	for (i = 2; i <= nc; i++) {
		x = ca[i]; j = i - 1
		while (j >= 1 && ca[j] + 0 > x + 0) { ca[j + 1] = ca[j]; j-- }
		ca[j + 1] = x
	}
	out = ""
	for (i = 1; i <= nc; i++)
		out = out "s/" ESC_S esc_pat(cntbyte(ca[i])) "/" rep(" ", ca[i]) "/g" LF
	return out
}

function xp_ship_sed(   i, idx, out) {
	out = ""
	for (i = 1; i <= XPN; i++) {
		idx = XO[i]
		out = out "s/" ESC_U lenbyte(length(XP_U[idx])) \
		      esc_pat(cntbyte(XP_N[idx])) esc_pat(XP_U[idx]) \
		      "/" rep(XP_U[idx], XP_N[idx]) "/g" LF
	}
	return out
}

# The generated shell function text (empty if nothing can be generated).
function gen_code(   n, i, j, x, counts, out, xpgen) {
	out = ""
	xpgen = 1
	for (i = 1; i <= XPN; i++) if (!isplain(XP_U[i])) xpgen = 0
	if (length(SP_USED) == 0 && !(XPN && xpgen)) return ""

	out = "_shmenu_rle () {\n_e=$(printf '\\177')\n"
	if (length(SP_USED)) {
		n = 0
		for (i in SP_USED) { n++; _ca[n] = i }
		for (i = 2; i <= n; i++) {
			x = _ca[i]; j = i - 1
			while (j >= 1 && _ca[j] + 0 > x + 0) { _ca[j + 1] = _ca[j]; j-- }
			_ca[j + 1] = x
		}
		counts = ""
		for (i = 1; i <= n; i++) counts = counts " " _ca[i]
		out = out "for _i in" counts "\ndo\n" \
		    "\t_d=$(printf \"%${_i}s\" '')\n" \
		    "\t_c=$(printf \"\\\\$(printf %03o $((_i+32)))\")\n" \
		    "\tcase $_i in 4|10|14|15|59|60|61|62) _p=\"\\\\$_c\" ;; *) _p=$_c ;; esac\n" \
		    "\tprintf 's/%s%s/%s/g\\n' \"$_e\" \"$_p\" \"$_d\"\ndone\n"
	}
	if (XPN && xpgen) {
		out = out "_x=$(printf '\\007')\nwhile IFS= read -r _l\ndo\n" \
		    "\t_len=${_l%\"${_l#?}\"}\n\t_rest=${_l#?}\n" \
		    "\t_n=${_rest##*=}\n\t_xu=${_rest%=*}\n" \
		    "\t_c=$(printf \"\\\\$(printf %03o $((_n+32)))\")\n" \
		    "\tcase $_n in 4|10|14|15|59|60|61|62) _cp=\"\\\\$_c\" ;; *) _cp=$_c ;; esac\n" \
		    "\t_d=$_xu\n\t_k=1\n" \
		    "\twhile test \"$_k\" -lt \"$_n\"\ndo _d=$_d$_xu; _k=$((_k+1))\ndone\n" \
		    "\tprintf 's/%s%s%s%s/%s/g\\n' \"$_x\" \"$_len\" \"$_cp\" \"$_xu\" \"$_d\"\n" \
		    "done <<'__SHMENU_RLE__'\n"
		for (i = 1; i <= XPN; i++) {
			j = XO[i]
			out = out lenbyte(length(XP_U[j])) XP_U[j] "=" XP_N[j] LF
		}
		out = out "__SHMENU_RLE__\n"
	}
	if (ESC_LIT)
		out = out "\tprintf 's/" ESC_S ESC_M "/" ESC_S "/g\\ns/" ESC_U ESC_M "/" ESC_U "/g\\n'\n"
	out = out "}\n"
	return out
}

function lit_sed() {
	if (!ESC_LIT) return ""
	return "s/" ESC_S ESC_M "/" ESC_S "/g" LF "s/" ESC_U ESC_M "/" ESC_U "/g" LF
}

function tables_init(   i, xpgen, ship, gensh) {
	xp_order()
	SP_SED = space_ship_sed()
	XP_SED = xp_ship_sed()
	SHIP_SED = SP_SED XP_SED lit_sed()
	ship = length(SHIP_SED)

	xpgen = 1
	for (i = 1; i <= XPN; i++) if (!isplain(XP_U[i])) xpgen = 0
	GEN_SH = gen_code()
	GEN_SED = (XPN && !xpgen) ? XP_SED : ""
	gensh = length(GEN_SH) + length(GEN_SED) + length(APPEND)
	GEN_LEN = gensh
	SHIP_LEN = ship
}

function rle_cost() {
	if (GEN_SH != "" && GEN_LEN < SHIP_LEN) return GEN_LEN
	return SHIP_LEN
}

# ── branch store ────────────────────────────────────────────────────────────

function find_branch(order, rf,   i) {
	for (i = 1; i <= nb; i++)
		if (B_ORDER[i] == order && B_RLE[i] == rf) return i
	return 0
}

function set_branch(order, rf, k, nm, size, rules,   b, i) {
	b = find_branch(order, rf)
	if (b == 0) { nb++; b = nb; B_ORDER[b] = order; B_RLE[b] = rf }
	B_K[b] = k; B_NM[b] = nm; B_SIZE[b] = size; B_RULES[b] = rules
	for (i = 0; i < nm; i++) { B_L[b, i] = BL[i]; B_R[b, i] = BR[i]; B_C[b, i] = BC[i] }
}

# Append a candidate without replacing an existing branch (exact retrains).
function add_branch(order, rf, k, nm, size, rules,   b, i) {
	nb++; b = nb
	B_ORDER[b] = order; B_RLE[b] = rf
	B_K[b] = k; B_NM[b] = nm; B_SIZE[b] = size; B_RULES[b] = rules
	for (i = 0; i < nm; i++) { B_L[b, i] = BL[i]; B_R[b, i] = BR[i]; B_C[b, i] = BC[i] }
}

# ── evaluation ──────────────────────────────────────────────────────────────

function eval_base(base, rf,   klist, nk, gi, k, ws, enc, cnt, a, bwbest,
                   bw_k, bw_a, wbbest, wb_k, wb_a, i, nm) {
	nk = split(grid, klist, " ")
	wbbest = -1; best_wb_k = -1
	bwbest = -1; best_bw_k = -1

	# words->BPE: count words on the base once
	wcount(base); WSEL_N = wselect()

	for (gi = 1; gi <= nk; gi++) {
		k = klist[gi] + 0
		if (k > 23) continue
		ws = wapply(base, k, 0)
		cnt = wrule_bytes(k)
		bpe_train(sample_of(ws, sample), 23 - k, k)
		enc = bpe_apply(ws, BN)
		a = length(enc) + cnt + brule_bytes(BN) + WRAP + (rf ? rle_cost() : 0)
		if (wbbest < 0 || a < wbbest) {
			wbbest = a; best_wb_k = k
			set_branch("WB", rf, k, BN, a, cnt + brule_bytes(BN))
		}
	}

	if (index(modes, "BW")) {
		bpe_train(sample_of(base, sample), 23, 0)
		for (i = 0; i < BN; i++) { C23L[i] = BL[i]; C23R[i] = BR[i]; C23C[i] = BC[i] }
		C23N = BN
		for (gi = 1; gi <= nk; gi++) {
			k = klist[gi] + 0
			if (k > 23) continue
			nm = (23 - k < C23N) ? 23 - k : C23N
			enc = base
			for (i = 0; i < nm; i++)
				enc = apply_pair(enc, C23L[i], C23R[i], byte(C23C[i]))
			wcount(enc); WSEL_N = wselect()
			enc = wapply(enc, k, 23 - k)
			cnt = wrule_bytes(k)
			a = length(enc) + cnt + brule_bytes(nm) + WRAP + (rf ? rle_cost() : 0)
			if (bwbest < 0 || a < bwbest) {
				bwbest = a; best_bw_k = k
				for (i = 0; i < nm; i++) { BL[i] = C23L[i]; BR[i] = C23R[i]; BC[i] = C23C[i] }
				set_branch("BW", rf, k, nm, a, cnt + brule_bytes(nm))
			}
		}
	}
}

# Three-test: RLE prepended to the winning order only.
function eval_winner_order(base, rf,   klist, nk, gi, k, ws, enc, cnt, a,
                           wb0, bw0, i, nm) {
	wb0 = -1; bw0 = -1
	for (i = 1; i <= nb; i++) {
		if (B_RLE[i] != 0) continue
		if (B_ORDER[i] == "WB" && (wb0 < 0 || B_SIZE[i] < wb0)) wb0 = B_SIZE[i]
		if (B_ORDER[i] == "BW" && (bw0 < 0 || B_SIZE[i] < bw0)) bw0 = B_SIZE[i]
	}
	nk = split(grid, klist, " ")
	if (wb0 >= 0 && (bw0 < 0 || wb0 <= bw0)) {
		wcount(base); WSEL_N = wselect()
		for (gi = 1; gi <= nk; gi++) {
			k = klist[gi] + 0
			if (k > 23) continue
			ws = wapply(base, k, 0)
			cnt = wrule_bytes(k)
			bpe_train(sample_of(ws, sample), 23 - k, k)
			enc = bpe_apply(ws, BN)
			a = length(enc) + cnt + brule_bytes(BN) + WRAP + rle_cost()
			if (find_branch("WB", rf) == 0 || a < B_SIZE[find_branch("WB", rf)])
				set_branch("WB", rf, k, BN, a, cnt + brule_bytes(BN))
		}
	} else if (bw0 >= 0) {
		bpe_train(sample_of(base, sample), 23, 0)
		for (i = 0; i < BN; i++) { C23L[i] = BL[i]; C23R[i] = BR[i]; C23C[i] = BC[i] }
		C23N = BN
		for (gi = 1; gi <= nk; gi++) {
			k = klist[gi] + 0
			if (k > 23) continue
			nm = (23 - k < C23N) ? 23 - k : C23N
			enc = base
			for (i = 0; i < nm; i++)
				enc = apply_pair(enc, C23L[i], C23R[i], byte(C23C[i]))
			wcount(enc); WSEL_N = wselect()
			enc = wapply(enc, k, 23 - k)
			cnt = wrule_bytes(k)
			a = length(enc) + cnt + brule_bytes(nm) + WRAP + rle_cost()
			if (find_branch("BW", rf) == 0 || a < B_SIZE[find_branch("BW", rf)]) {
				for (i = 0; i < nm; i++) { BL[i] = C23L[i]; BR[i] = C23R[i]; BC[i] = C23C[i] }
				set_branch("BW", rf, k, nm, a, cnt + brule_bytes(nm))
			}
		}
	}
}

# Full-stream retraining of each branch's winner.
function exact_pass(   rf, base, i, b, k, ws, enc, cnt, a, best, bk, bnm,
                      klist, nk, gi, x, nm) {
	for (rf = 0; rf <= (RLE_STREAM != "" ? 1 : 0); rf++) {
		base = rf ? RLE_STREAM : DATA

		b = find_branch("BW", rf)
		if (b > 0) {
			bpe_train(base, 23, 0)
			for (i = 0; i < BN; i++) { C23L[i] = BL[i]; C23R[i] = BR[i]; C23C[i] = BC[i] }
			C23N = BN
			best = -1; bk = -1; bnm = 0
			nk = split(grid, klist, " ")
			for (gi = 1; gi <= nk; gi++) {
				k = klist[gi] + 0
				if (k > 23) continue
				nm = (23 - k < C23N) ? 23 - k : C23N
				enc = base
				for (i = 0; i < nm; i++)
					enc = apply_pair(enc, C23L[i], C23R[i], byte(C23C[i]))
				wcount(enc); WSEL_N = wselect()
				enc = wapply(enc, k, 23 - k)
				cnt = wrule_bytes(k)
				a = length(enc) + cnt + brule_bytes(nm) + WRAP + (rf ? rle_cost() : 0)
				if (best < 0 || a < best) { best = a; bk = k; bnm = nm }
			}
			if (bk >= 0) {
				for (i = 0; i < bnm; i++) { BL[i] = C23L[i]; BR[i] = C23R[i]; BC[i] = C23C[i] }
				add_branch("BW", rf, bk, bnm, best, 0)
			}
		}

		b = find_branch("WB", rf)
		if (b > 0) {
			k = B_K[b]
			wcount(base); WSEL_N = wselect()
			ws = wapply(base, k, 0)
			cnt = wrule_bytes(k)
			bpe_train(ws, 23 - k, k)          # full stream
			enc = bpe_apply(ws, BN)
			a = length(enc) + cnt + brule_bytes(BN) + WRAP + (rf ? rle_cost() : 0)
			add_branch("WB", rf, k, BN, a, cnt + brule_bytes(BN))
		}
	}
}

# ── emission ────────────────────────────────────────────────────────────────

function rule_text(order, k, nm,   i, out) {
	out = ""
	if (order == "BW") {
		wcount_emitted = 0
		# word rules first
		for (i = 1; i <= k && i <= WSEL_N; i++)
			out = out "s/" byte(CODE[23 - k + i - 1]) "/" WT[i] "/g" LF
		for (i = nm - 1; i >= 0; i--)
			out = out "s/" byte(B_C[EMIT_B, i]) "/" esc_rep(B_L[EMIT_B, i] B_R[EMIT_B, i]) "/g" LF
	} else {
		for (i = nm - 1; i >= 0; i--)
			out = out "s/" byte(B_C[EMIT_B, i]) "/" esc_rep(B_L[EMIT_B, i] B_R[EMIT_B, i]) "/g" LF
		for (i = 1; i <= k && i <= WSEL_N; i++)
			out = out "s/" byte(CODE[i - 1]) "/" WT[i] "/g" LF
	}
	return out
}

function esc_rep(u,   i, c, out, n) {
	out = ""; n = length(u)
	for (i = 1; i <= n; i++) {
		c = substr(u, i, 1)
		if (c == "&" || c == "\\" || c == "/") out = out "\\"
		out = out c
	}
	return out
}

function emit_all(   i, b, order, k, rf, nm, enc, cnt, rules, base, out, n,
                    left, right) {
	n = 0
	for (i = 1; i <= nb; i++) {
		b = i
		order = B_ORDER[b]; k = B_K[b]; rf = B_RLE[b]; nm = B_NM[b]
		base = rf ? RLE_STREAM : DATA
		if (order == "WB") {
			wcount(base); WSEL_N = wselect()
			enc = wapply(base, k, 0)
			for (x = 0; x < nm; x++) { BL[x] = B_L[b, x]; BR[x] = B_R[b, x]; BC[x] = B_C[b, x] }
			enc = bpe_apply(enc, nm)
			cnt = wrule_bytes(k)
			EMIT_B = b
			rules = rule_text("WB", k, nm)
		} else {
			for (x = 0; x < nm; x++) { BL[x] = B_L[b, x]; BR[x] = B_R[b, x]; BC[x] = B_C[b, x] }
			enc = base
			for (x = 0; x < nm; x++)
				enc = apply_pair(enc, B_L[b, x], B_R[b, x], byte(B_C[b, x]))
			wcount(enc); WSEL_N = wselect()
			enc = wapply(enc, k, 23 - k)
			cnt = wrule_bytes(k)
			EMIT_B = b
			rules = rule_text("BW", k, nm)
		}
		n++
		printf "%s", enc > (outprefix "." n ".enc")
		printf "%s", rules > (outprefix "." n ".rules")
		printf "%s %d %d %d %d\n", order, k, rf, nm,
			length(enc) + length(rules) + WRAP + (rf ? rle_cost() : 0) > (outprefix ".meta")
	}
	printf "%d\n", n > (outprefix ".n")
	if (RLE_STREAM != "") {
		printf "%s", SHIP_SED > (outprefix ".rleship.sed")
		printf "%s", GEN_SED > (outprefix ".rlegen.sed")
		printf "%s", GEN_SH > (outprefix ".rlegen.sh")
	} else {
		printf "" > (outprefix ".rleship.sed")
		printf "" > (outprefix ".rlegen.sed")
		printf "" > (outprefix ".rlegen.sh")
	}
}
SEARCH_AWK

_lvl=1
while test "$_lvl" -le "$LEVEL"
do
	level_params "$_lvl"
	LC_ALL=C awk -v src="$TMP/renamed" -v sample="$SAMPLE" -v grid="$GRID" \
		-v modes='WB BW' -v rlemode="$RLEMODE" -v exact="$EXACT" \
		-v asciibpe="$KSH93" \
		-v outprefix="$TMP/c$_lvl" -f "$TMP/search.awk" \
		|| die "the packer search failed at level $_lvl"
	_lvl=$((_lvl + 1))
done

# Level 0 is always a candidate (the keep-smaller rule).
if test "$EMBEDDED" -eq 1
then
	best_consider "$TMP/renamed"
else
	build_default "$TMP/renamed" 'lvl=0' "$TMP/def0" raw
	best_consider "$TMP/def0"
fi

# Every pooled candidate, both delivery forms.
_lvl=1
while test "$_lvl" -le "$LEVEL"
do
	_rlepref="$TMP/c$_lvl"
	_c=0
	while read -r _order _k _rf _nm _est
	do
		test -n "$_order" || continue
		_c=$((_c + 1))
		_enc="$TMP/c$_lvl.$_c.enc"
		_rules="$TMP/c$_lvl.$_c.rules"
		test -r "$_enc" || die "internal: missing candidate stream $_lvl.$_c"
		for _tbl in ship gen
		do
			if test "$_tbl" = gen
			then
				test "$_rf" -eq 1 || continue
				test -s "$_rlepref.rlegen.sh" || continue
			fi
			_rle="$([ "$_rf" -eq 1 ] && printf 'hybrid-%s' "$_tbl" || printf none)"
			_prov="lvl=$_lvl k=$_k m=$_nm rle=$_rle"
			build_embedded "$_enc" "$_rules" "$_rf" "$_tbl" \
				"$TMP/emb.$_lvl.$_c.$_tbl" "$_prov"
			check_embedded "$_enc" "$_rules" "$_rf" "$_tbl" \
				"candidate $_lvl.$_c ($_tbl)"
			if test "$EMBEDDED" -eq 1
			then
				best_consider "$TMP/emb.$_lvl.$_c.$_tbl"
			else
				build_default "$TMP/emb.$_lvl.$_c.$_tbl" "$_prov" \
					"$TMP/def.$_lvl.$_c.$_tbl" artifact
				best_consider "$TMP/def.$_lvl.$_c.$_tbl"
			fi
		done
	done < "$TMP/c$_lvl.meta"
	_lvl=$((_lvl + 1))
done

test -n "$_best" || die 'the packer produced no artifact'
parse_check "$_best"
if test "$EMBEDDED" -eq 1 && test "$KSH93" -eq 1
then
	check_utf8 "$_best" \
		|| die '--ksh93: the artifact is not valid UTF-8 (the source is not valid UTF-8?)'
fi
cat "$_best"
