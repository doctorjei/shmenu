#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# scripts/pack.sh — emit a size-reduced single-file script on STDOUT.
#
#   scripts/pack.sh APP > packed.sh
#
# TWO LAYERS.
#
# 1. STRIP. Full-line comments and blank lines are dropped, except inside a
#    here-document body, a multi-line quoted string, or a line continued from
#    the previous one. That parser boundary is deliberate: a build step that
#    understands more shell than this is a build step that can be wrong.
#
# 2. MATCH. The most valuable word tokens in the stripped payload (a token is
#    [A-Za-z_][A-Za-z0-9_]+, so it needs no sed escaping) are replaced with
#    single control bytes. The dictionary is generated from THIS payload, not
#    guessed; codes are inert ones (tab, newline, CR, BEL, BS, VT, FF and ESC
#    are never used). The wrapper carries the reverse rules and applies them
#    with sed before eval.
#
# THE WRAPPER IS A QUOTED HERE-DOCUMENT, not a `sed ... "$0"` extractor:
#
#     #!/usr/bin/env bash
#     # packed by ...
#     _shmenu_sed=$(cat <<'__SHMENU_SED__'
#     s/<ctl>/<token>/g
#     __SHMENU_SED__
#     )
#     eval "$(cat <<'__SHMENU_PAYLOAD__' | sed -e "$_shmenu_sed"
#     ...the packed script...
#     __SHMENU_PAYLOAD__
#     )"
#     exit $?
#
# A `$0` extractor cannot work when the script arrives on stdin, which is how
# an installer is normally delivered (`curl ... | bash`). This form can. It
# also means the artifact still passes `bash -n`: the payload is here-document
# data, not commands.
#
# GUARANTEES. The stripped payload is parse-checked with the interpreter its
# shebang names; the dictionary round-trip is verified byte for byte before
# anything is emitted; the artifact is buffered and parse-checked; stdout is
# the product and success is silent.
#
# Not a compressor in the gzip sense: no Huffman coding, no back-references —
# sed cannot decode those. It is minification plus a generated substitution
# table, decodable with cat/sed.

set -eu

SELF=${0##*/}
die () { printf '%s: %s\n' "$SELF" "$*" >&2; exit 1; }

NTOK_MAX=${NTOK_MAX:-0}
PAY_DELIM='__SHMENU_PAYLOAD__'
SED_DELIM='__SHMENU_SED__'

APP=${1:-}
case $APP in
	''|-h|--help)
		cat <<'EOF'
usage: pack.sh APP

Emit APP stripped of full-line comments and blank lines (here-document
bodies, multi-line strings and continued lines are never touched), with the
most frequent word tokens replaced by control bytes and restored by sed in
the wrapper. Silent on success; stdout is the artifact.
EOF
		test -n "$APP" && exit 0 || exit 2 ;;
	-*) die "unknown option: $APP" ;;
esac
test -r "$APP" || die "cannot read app: $APP"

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
		# A '#' at a word start begins a comment: stop scanning here, so a
		# quote in the comment tail cannot poison the state for later lines.
		if (c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[ \t;&|()]/)) {
			cont = (substr(s, length(s), 1) == "\\")
			return
		}
		if (c == "<" && substr(s, i + 1, 1) == "<") {
			if (substr(s, i + 2, 1) == "<") { i += 2; continue }   # <<<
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
awk -f "$TMP/strip.awk" "$APP" > "$TMP/payload"
test -s "$TMP/payload" || die 'the stripped payload is empty'

# ── 2. Match: generate the substitution table ───────────────────────────────
cat > "$TMP/dict.awk" <<'AWK'
# Score every word token by its net saving (occurrences * (len-1), less the
# rule it costs), take the best N, and emit the forward and reverse sed
# programs. Tokens are word characters only, so no sed escaping is needed.
BEGIN {
	n = n + 0
	ncode = 0
	for (i = 1; i <= 31; i++)
		if (i != 7 && i != 8 && i != 9 && i != 10 && i != 11 && i != 12 && i != 13 && i != 27) {
			ncode++; code[ncode] = i
		}
	if (n > ncode) n = ncode
	k = 0
}
{ buf = buf $0 "\n" }
END {
	text = buf
	while (match(text, /[A-Za-z_][A-Za-z0-9_]{2,}/)) {
		t = substr(text, RSTART, RLENGTH)
		cnt[t]++
		text = substr(text, RSTART + RLENGTH)
	}
	for (t in cnt) {
		L = length(t)
		s = cnt[t] * (L - 1) - (L + 8)
		if (s > 0) { k++; tok[k] = t; sc[k] = s }
	}
	for (i = 2; i <= k; i++) {
		a = tok[i]; b = sc[i]; j = i - 1
		while (j >= 1 && sc[j] < b) { tok[j + 1] = tok[j]; sc[j + 1] = sc[j]; j-- }
		tok[j + 1] = a; sc[j + 1] = b
	}
	if (k > n) k = n
	for (i = 1; i <= k; i++) {
		printf "s/%s/%c/g\n", tok[i], code[i] > fwd
		printf "s/%c/%s/g\n", code[i], tok[i] > rev
	}
	close(fwd); close(rev)
	print k
}
AWK
if test "$NTOK_MAX" -le 0
then
	_ntok=0
	: > "$TMP/fwd.sed"
	: > "$TMP/rev.sed"
else
	_ntok=$(awk -v n="$NTOK_MAX" -v fwd="$TMP/fwd.sed" -v rev="$TMP/rev.sed" \
		-f "$TMP/dict.awk" "$TMP/payload")
	test "$_ntok" -ge 0 || die 'dictionary generation failed'
fi

if test "$_ntok" -gt 0
then
	sed -f "$TMP/fwd.sed" "$TMP/payload" > "$TMP/packed"
	sed -f "$TMP/rev.sed" "$TMP/packed" > "$TMP/unpacked"
	cmp -s "$TMP/payload" "$TMP/unpacked" || \
		die 'the dictionary round-trip is not exact'
else
	cp "$TMP/payload" "$TMP/packed"
fi

# The data must not contain either here-document terminator as a own line.
if grep -qxF "$PAY_DELIM" "$TMP/packed" || grep -qxF "$SED_DELIM" "$TMP/packed"
then
	die 'the packed payload contains a here-document terminator'
fi

# ── 3. Checks ───────────────────────────────────────────────────────────────
IFS= read -r _first < "$APP" || _first=''
# The interpreter is the LAST word of the shebang ("#!/usr/bin/env bash") or
# the basename of a direct path ("#!/bin/sh").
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
"$_intr" -n "$TMP/payload" || die "the stripped payload does not parse under $_intr"

# ── 4. Emit ─────────────────────────────────────────────────────────────────
_orig=$(wc -c < "$APP")
{
	if test -n "$_first"
	then printf '%s\n' "$_first"
	else printf '%s\n' '#!/bin/sh'
	fi
	printf '# packed by shmenu scripts/pack.sh: %s bytes ->\n' "$_orig"
	if test "$_ntok" -gt 0
	then
		# ksh93 lacks `local`; compat.sh aliases it to typeset, but an alias is
		# PARSE-TIME and the eval below parses the whole payload before any of
		# it runs. Define the alias first, exactly as the payload does when it
		# is a plain file. The case never matches on other shells.
		printf '%s\n' 'case ${KSH_VERSION:-} in *"Version AJM"*) alias local=typeset 2>/dev/null || : ;; esac'
		printf '_shmenu_sed=$(cat <<%s%s%s\n' "'" "$SED_DELIM" "'"
		cat "$TMP/rev.sed"
		printf '%s\n' "$SED_DELIM"
		printf ')\n'
		printf 'eval "$(cat <<%s%s%s | sed -e "$_shmenu_sed"\n' "'" "$PAY_DELIM" "'"
		cat "$TMP/packed"
		printf '%s\n' "$PAY_DELIM"
		printf ')"\n'
		printf 'exit $?\n'
	else
		# Plain stripped script: no wrapper. The shell reads it as a file, so
		# parse-time aliases behave exactly as in the source.
		tail -n +2 "$TMP/payload"
	fi
} > "$TMP/out"

# Fill the final size into the provenance line.
_packed=$(wc -c < "$TMP/out")
awk -v p="$_packed" -v t="$_ntok" \
	'NR == 2 { printf "%s %s bytes, %s tokens\n", $0, p, t; next } { print }' \
	"$TMP/out" > "$TMP/out2"
mv "$TMP/out2" "$TMP/out"

# The artifact must parse: the payload is here-document data, not commands.
"$_intr" -n "$TMP/out" || die "the packed artifact does not parse under $_intr"

cat "$TMP/out"
