#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# scripts/pack.sh — emit a size-reduced single-file script on STDOUT.
#
#   scripts/pack.sh --pack APP > packed.sh   # pack
#   scripts/pack.sh APP                      # leave as is (the identity)
#
# ONE FLAG, ONE PIPELINE. `--pack` runs all three stages in the only order that
# works; the stages are internal.
#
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
#    Short names are chosen from 2-char sequences absent from the script, so no
#    collision is possible.
# 3. ENCODE. The most valuable word tokens left after renaming are replaced by
#    single inert control bytes (ASCII C0 only — never 0x80+, which can hang
#    ksh93 under a UTF-8 locale). The wrapper restores them with `LC_ALL=C sed`
#    before eval. The dictionary is generated from this payload, never guessed.
#
# THE WRAPPER IS A QUOTED HERE-DOCUMENT, not a `sed ... "$0"` extractor:
#
#     #!/usr/bin/env bash
#     # packed by ...
#     case ${KSH_VERSION:-} in *"Version AJM"*) alias local=typeset ... ;; esac
#     _shmenu_sed=$(cat <<'__SHMENU_SED__'
#     s/<ctl>/<token>/g
#     __SHMENU_SED__
#     )
#     eval "$(cat <<'__SHMENU_PAYLOAD__' | LC_ALL=C sed -e "$_shmenu_sed"
#     ...the packed script...
#     __SHMENU_PAYLOAD__
#     )"
#     exit $?
#
# The `$0` extractor would break `curl ... | bash`; this form does not. The ksh
# alias is needed because an alias is PARSE-TIME and the eval parses the whole
# payload before running it (compat.sh's ksh `local` fix would otherwise miss).
#
# GUARANTEES. The stripped and renamed payloads parse under the interpreter the
# shebang names; the dictionary round-trip is verified byte for byte; the
# artifact is buffered and parse-checked. Every byte-oriented pass and check
# runs under LC_ALL=C (they must not depend on the caller's locale); the payload
# itself keeps the caller's locale at run time. stdout is the product and
# success is silent.

set -eu

SELF=${0##*/}
die () { printf '%s: %s\n' "$SELF" "$*" >&2; exit 1; }

NTOK_MAX=23
PAY_DELIM='__SHMENU_PAYLOAD__'
SED_DELIM='__SHMENU_SED__'

PACK=0
APP=''
while test $# -gt 0
do
	case $1 in
		--pack)   PACK=1; shift ;;
		-h|--help)
			cat <<'EOF'
usage: pack.sh [--pack] APP

With --pack, emit APP stripped of comments and blank lines, with its defined
identifiers renamed and its remaining frequent word tokens encoded as control
bytes (decoded by the wrapper with sed). Without --pack, emit APP unchanged.
Silent on success; stdout is the product.
EOF
			exit 0 ;;
		-*) die "unknown option: $1" ;;
		*)  test -z "$APP" || die 'only one app may be packed'
		    APP=$1; shift ;;
	esac
done
test -n "$APP" || die 'usage: pack.sh [--pack] APP'
test -r "$APP" || die "cannot read app: $APP"

if test "$PACK" -eq 0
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
LC_ALL=C "$_intr" -n "$TMP/payload" || die "the stripped payload does not parse under $_intr"
LC_ALL=C "$_intr" -n "$TMP/renamed" || die "the renamed payload does not parse under $_intr"

# ── 3. Encode ───────────────────────────────────────────────────────────────
cat > "$TMP/dict.awk" <<'AWK'
# Score every word token by its net saving (occurrences * (len-1), less the
# rule it costs), take the best N, and emit the forward and reverse sed
# programs. Word characters only, so no sed escaping is needed.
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
_ntok=$(LC_ALL=C awk -v n="$NTOK_MAX" -v fwd="$TMP/fwd.sed" -v rev="$TMP/rev.sed" \
	-f "$TMP/dict.awk" "$TMP/renamed")
LC_ALL=C sed -f "$TMP/fwd.sed" "$TMP/renamed" > "$TMP/packed"
LC_ALL=C sed -f "$TMP/rev.sed" "$TMP/packed" > "$TMP/unpacked"
cmp -s "$TMP/renamed" "$TMP/unpacked" || die 'the dictionary round-trip is not exact'

# ── 4. Emit ─────────────────────────────────────────────────────────────────
_orig=$(wc -c < "$APP")
{
	if test -n "$_first"
	then printf '%s\n' "$_first"
	else printf '%s\n' '#!/bin/sh'
	fi
	printf '# packed by shmenu scripts/pack.sh: %s bytes ->\n' "$_orig"
	printf '%s\n' 'case ${KSH_VERSION:-} in *"Version AJM"*) alias local=typeset 2>/dev/null || : ;; esac'
	printf '_shmenu_sed=$(cat <<%s%s%s\n' "'" "$SED_DELIM" "'"
	cat "$TMP/rev.sed"
	printf '%s\n' "$SED_DELIM"
	printf ')\n'
	printf 'eval "$(cat <<%s%s%s | LC_ALL=C sed -e "$_shmenu_sed"\n' "'" "$PAY_DELIM" "'"
	cat "$TMP/packed"
	printf '%s\n' "$PAY_DELIM"
	printf ')"\n'
	printf 'exit $?\n'
} > "$TMP/out"

_packed=$(wc -c < "$TMP/out")
awk -v p="$_packed" -v t="$_ntok" -v r="$_nren" \
	'NR == 2 { printf "%s %s bytes, %s tokens, %s renames\n", $0, p, t, r; next } { print }' \
	"$TMP/out" > "$TMP/out2"
mv "$TMP/out2" "$TMP/out"

LC_ALL=C "$_intr" -n "$TMP/out" || die "the packed artifact does not parse under $_intr"

cat "$TMP/out"
