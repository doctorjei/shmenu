#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# scripts/line-based.sh — materialize the line-based package from a git ref.
#
#   line-based.sh --out DIR [--ref REF]
#
# Extracts REF with `git archive`, copies the package overlay over it, deletes
# the paths in packaging/line-based/exclude.txt, strips `#@full-only` blocks,
# regenerates the README documentation index from docs/*.md, and checks that no
# marker or packaging source survived. Silent on success; errors on stderr.
#
# `main` is the only source branch: this is how the line-based release is
# built. The output is a plain tree; scripts/release.sh archives it.

set -eu

LC_ALL=C
export LC_ALL

# zsh does not glob an unquoted variable expansion by default, and the
# manifest's patterns rely on exactly that.
if test -n "${ZSH_VERSION:-}"; then setopt GLOB_SUBST 2>/dev/null || :; fi

SELF=${0##*/}
die () { printf '%s: %s\n' "$SELF" "$*" >&2; exit 1; }

usage () {
	cat <<'EOF'
usage: line-based.sh --out DIR [OPTIONS]

Materialize the line-based package tree from a git ref.

  --out DIR   output directory (created; must be empty or absent) (required)
  --ref REF   git ref to generate from (default: main)
  -h, --help  this text

Reads packaging/line-based/{exclude.txt,overlay}. Silent on success.
EOF
}

OUT=''
REF=main

while test $# -gt 0
do
	case $1 in
		--out)     test $# -ge 2 || die '--out needs a value'
		           OUT=$2; shift 2 ;;
		--ref)     test $# -ge 2 || die '--ref needs a value'
		           REF=$2; shift 2 ;;
		-h|--help) usage; exit 0 ;;
		*)         die "unknown option: $1" ;;
	esac
done

test -n "$OUT" || die 'usage: line-based.sh --out DIR (see --help)'

git rev-parse --git-dir >/dev/null 2>&1 || die 'not inside a git repository'
ROOT=$(git rev-parse --show-toplevel) || die 'cannot find the repository root'
SHA=$(git rev-parse --verify "$REF^{commit}" 2>/dev/null) \
	|| die "no such ref: $REF"

mkdir -p "$OUT" || die "cannot create output directory: $OUT"
OUT=$(cd "$OUT" && pwd) || die "cannot resolve output directory: $OUT"
test -z "$(ls -A "$OUT" 2>/dev/null)" || die "output directory is not empty: $OUT"

TMP=$(mktemp -d "${TMPDIR:-/tmp}/shmenu-lb.XXXXXX") \
	|| die 'cannot create a temporary directory'
trap 'rm -rf "$TMP"' EXIT INT TERM HUP

# ─── Extract the ref ────────────────────────────────────────────
git -C "$ROOT" archive --format=tar "$SHA" \
	| tar -x -f - -C "$OUT" || die "failed to extract $REF"

PKG=$OUT/packaging/line-based
test -d "$PKG" || die 'packaging/line-based is missing from the ref'
test -f "$PKG/exclude.txt" || die 'packaging/line-based/exclude.txt is missing'
test -d "$PKG/overlay" || die 'packaging/line-based/overlay is missing'

# ─── Apply the package overlay ──────────────────────────────────
( cd "$PKG/overlay" && tar -cf - . ) | ( cd "$OUT" && tar -xf - ) \
	|| die 'failed to apply the package overlay'

# ─── Delete the excluded paths ──────────────────────────────────
# Patterns expand against the tree root. A leading `!` re-includes an earlier
# match, so an all-but-one glob can be written without listing the keeper.
LIST=$TMP/exclude.list
KEEP=$TMP/keep.list
: > "$LIST"
: > "$KEEP"

cd "$OUT" || die "cannot enter output directory: $OUT"
while IFS= read -r _pat || test -n "$_pat"
do
	case $_pat in ''|'#'*) continue ;; esac
	_mode=del
	case $_pat in '!'*) _mode=keep; _pat=${_pat#!} ;; esac
	case $_pat in /*|*..*) die "manifest path must be relative and stay inside the tree: $_pat" ;; esac
	# Unquoted on purpose: the manifest's globs are the point.
	for _m in $_pat
	do
		test -e "$_m" || continue
		if test "$_mode" = keep
		then printf '%s\n' "$_m" >> "$KEEP"
		else printf '%s\n' "$_m" >> "$LIST"
		fi
	done
done < "$PKG/exclude.txt"

if test -s "$KEEP"
then
	awk 'NR == FNR { keep[$0] = 1; next } !($0 in keep)' "$KEEP" "$LIST" \
		> "$TMP/exclude.filtered" || die 'failed to apply manifest re-includes'
	mv "$TMP/exclude.filtered" "$LIST"
fi

while IFS= read -r _m
do
	rm -rf "$_m" || die "failed to remove: $_m"
done < "$LIST"

# ─── Strip full-only blocks ─────────────────────────────────────
if grep -rl '#@full-only' "$OUT" > "$TMP/marked" 2>/dev/null
then
	while IFS= read -r _f
	do
		awk '
			/#@full-only-end/ {
				if (!inb) bad = 1
				inb = 0
				# A block surrounded by blank lines must not leave two
				# behind: eat the blank line that follows the end marker.
				eat = prevblank
				next
			}
			/#@full-only/ {
				if (inb) bad = 1
				inb = 1
				next
			}
			inb { next }
			{
				if (eat && $0 ~ /^[[:space:]]*$/) { eat = 0; next }
				eat = 0
				print
				prevblank = ($0 ~ /^[[:space:]]*$/)
			}
			END { if (inb || bad) exit 1 }
		' "$_f" > "$_f.lb" || { rm -f "$_f.lb"; die "unbalanced markers: $_f"; }
		mv "$_f.lb" "$_f"
	done < "$TMP/marked"
fi

# ─── Regenerate the README documentation index ──────────────────
README=$OUT/README.md
if test -f "$README" && grep -q '#@docs-index' "$README"
then
	IDX=$TMP/docs.index
	: > "$IDX"
	for _d in "$OUT"/docs/*.md
	do
		test -f "$_d" || continue
		_base=${_d##*/}
		_title=$(sed -n 's/^# //p' "$_d" | head -n 1)
		test -n "$_title" || _title=$_base
		printf -- '- [%s](docs/%s)\n' "$_title" "$_base" >> "$IDX"
	done
	awk -v idx="$IDX" '
		BEGIN { while ((getline line < idx) > 0) block = block line "\n" }
		/#@docs-index-end/ { printf "%s", block; skip = 0; next }
		/#@docs-index/     { skip = 1; next }
		!skip { print }
	' "$README" > "$README.lb" || die 'failed to regenerate the README index'
	mv "$README.lb" "$README"
fi

# ─── The package must be clean of build-time sources and markers ─
if grep -rq '#@full-only' "$OUT" 2>/dev/null
then die 'full-only markers survived generation'
fi
if test -e "$OUT/packaging/line-based" || test -e "$OUT/scripts/line-based.sh"
then die 'packaging sources survived generation'
fi
if test -f "$README" && grep -q '#@docs-index' "$README"
then die 'docs index markers survived generation'
fi

exit 0
