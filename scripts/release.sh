#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# scripts/release.sh — build source release tarballs.
#
#   release.sh --tag TAG [--flavors both|main|line-based] [--out DIR]
#              [--main-ref REF] [--line-based-ref REF]
#
# Each flavor archives a git ref with `git archive` (tracked files only) and
# gzip -9n, so the tarballs are deterministic. Emits
# shmenu-<flavor>-<tag>-<shortsha>.tar.gz, SHA256SUMS (covering the archives)
# and RELEASE.md (notes with each flavor's commit). Silent on success; errors
# on stderr. The line-based flavor archives the line-based branch; the
# generated-from-main flavor is not implemented yet.

set -eu

SELF=${0##*/}
die () { printf '%s: %s\n' "$SELF" "$*" >&2; exit 1; }

usage () {
	cat <<'EOF'
usage: release.sh --tag TAG [OPTIONS]

Build source release tarballs from git refs.

  --tag TAG              release tag, e.g. 2026.12.10 (required)
  --flavors LIST         both (default), main, or line-based
  --out DIR              output directory (default: dist)
  --main-ref REF         main flavor ref (default: main)
  --line-based-ref REF   line-based flavor ref (default: line-based)
  -h, --help             this text

Writes shmenu-<flavor>-<tag>-<shortsha>.tar.gz, SHA256SUMS, RELEASE.md.
Deterministic: git archive | gzip -9n. Silent on success.
EOF
}

TAG=''
FLAVORS=both
OUT=dist
MAIN_REF=main
LINE_REF=line-based

while test $# -gt 0
do
	case $1 in
		--tag)              test $# -ge 2 || die '--tag needs a value'
		                    TAG=$2; shift 2 ;;
		--flavors)          test $# -ge 2 || die '--flavors needs a value'
		                    FLAVORS=$2; shift 2 ;;
		--out)              test $# -ge 2 || die '--out needs a value'
		                    OUT=$2; shift 2 ;;
		--main-ref)         test $# -ge 2 || die '--main-ref needs a value'
		                    MAIN_REF=$2; shift 2 ;;
		--line-based-ref)   test $# -ge 2 || die '--line-based-ref needs a value'
		                    LINE_REF=$2; shift 2 ;;
		-h|--help)          usage; exit 0 ;;
		*)                  die "unknown option: $1" ;;
	esac
done

test -n "$TAG" || die 'usage: release.sh --tag TAG (see --help)'
case $FLAVORS in
	both|main|line-based) ;;
	*) die "invalid --flavors: $FLAVORS (both, main or line-based)" ;;
esac

git rev-parse --git-dir >/dev/null 2>&1 || die 'not inside a git repository'
ROOT=$(git rev-parse --show-toplevel) || die 'cannot find the repository root'
cd "$ROOT"
mkdir -p "$OUT"

if command -v sha256sum >/dev/null 2>&1
then _sha () { sha256sum "$@"; }
elif command -v shasum >/dev/null 2>&1
then _sha () { shasum -a 256 "$@"; }
else die 'sha256sum or shasum is required'
fi

_rows="$OUT/.rows.$$"
trap 'rm -f "$_rows"' EXIT INT TERM HUP
: > "$_rows"

build_flavor () {
	_flavor=$1 _ref=$2
	_sha=$(git rev-parse --verify "$_ref^{commit}" 2>/dev/null) \
		|| die "no such ref: $_ref"
	_short=$(git rev-parse --short "$_sha")
	_out="$OUT/shmenu-$_flavor-$TAG-$_short.tar.gz"
	git archive --format=tar --prefix="shmenu-$_flavor-$TAG/" "$_sha" \
		| gzip -9n > "$_out" || die "failed to archive $_ref"
	test -s "$_out" || die "empty archive for $_ref"
	printf '%s\t%s\t%s\n' "$_flavor" "$_sha" "$_out" >> "$_rows"
}

case $FLAVORS in
	both)      build_flavor main "$MAIN_REF"
	           build_flavor line-based "$LINE_REF" ;;
	main)      build_flavor main "$MAIN_REF" ;;
	line-based) build_flavor line-based "$LINE_REF" ;;
esac

# SHA256SUMS over the archives, in the output directory.
(
	cd "$OUT" || exit 1
	_sha shmenu-*-"$TAG"-*.tar.gz > SHA256SUMS
) || die 'failed to write SHA256SUMS'

{
	printf '# shmenu %s\n\n' "$TAG"
	printf 'Source release tarballs, built with `scripts/release.sh`\n'
	printf '(tracked files only; deterministic `git archive | gzip -9n`).\n\n'
	printf '| flavor | commit | archive |\n|---|---|---|\n'
	while IFS='	' read -r _flavor _sha _out
	do
		printf '| %s | `%s` | `%s` |\n' "$_flavor" "$_sha" "${_out##*/}"
	done < "$_rows"
	printf '\nChecksums: `SHA256SUMS`.\n'
} > "$OUT/RELEASE.md"

exit 0
