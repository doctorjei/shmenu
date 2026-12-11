#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# scripts/release.sh — build source release tarballs.
#
#   release.sh --tag TAG [--flavors both|main|line-based] [--out DIR]
#              [--main-ref REF] [--from-main | --line-based-ref REF]
#              [--no-test]
#
# The main flavor archives a git ref with `git archive` (tracked files only).
# The line-based flavor is GENERATED from `main` by scripts/line-based.sh —
# `main` is the only source branch. `--line-based-ref REF` keeps the old
# archive-a-branch mode for comparison until the branch is retired.
#
# Archives are deterministic: `git archive | gzip -9n` for the main flavor, and
# a sorted GNU tar with a fixed mtime for the generated tree. Emits
# shmenu-<flavor>-<tag>-<shortsha>.tar.gz, SHA256SUMS and RELEASE.md. Silent on
# success; errors on stderr.

set -eu

SELF=${0##*/}
die () { printf '%s: %s\n' "$SELF" "$*" >&2; exit 1; }

usage () {
	cat <<'EOF'
usage: release.sh --tag TAG [OPTIONS]

Build source release tarballs.

  --tag TAG              release tag, e.g. 2026.12.10 (required)
  --flavors LIST         both (default), main, or line-based
  --out DIR              output directory (default: dist)
  --main-ref REF         main flavor ref (default: main)
  --from-main            generate the line-based flavor from --main-ref
                         (default; mutually exclusive with --line-based-ref)
  --line-based-ref REF   build the line-based flavor from a git ref instead
                         (legacy branch mode, used as a comparison gate)
  --no-test              skip the generated tree's unit suite
  -h, --help             this text

Writes shmenu-<flavor>-<tag>-<shortsha>.tar.gz, SHA256SUMS, RELEASE.md.
Silent on success.
EOF
}

TAG=''
FLAVORS=both
OUT=dist
MAIN_REF=main
LINE_MODE=from-main
LINE_REF=line-based
TEST=yes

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
		--from-main)        LINE_MODE=from-main; shift ;;
		--line-based-ref)   test $# -ge 2 || die '--line-based-ref needs a value'
		                    LINE_MODE=ref; LINE_REF=$2; shift 2 ;;
		--no-test)          TEST=no; shift ;;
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
then _hash () { sha256sum "$@"; }
elif command -v shasum >/dev/null 2>&1
then _hash () { shasum -a 256 "$@"; }
else die 'sha256sum or shasum is required'
fi

_rows="$OUT/.rows.$$"
_tmpdir=''
cleanup () {
	rm -f "$_rows"
	test -z "$_tmpdir" || rm -rf "$_tmpdir"
}
trap cleanup EXIT INT TERM HUP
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

build_line_from_main () {
	_sha=$(git rev-parse --verify "$MAIN_REF^{commit}" 2>/dev/null) \
		|| die "no such ref: $MAIN_REF"
	_short=$(git rev-parse --short "$_sha")
	_out="$OUT/shmenu-line-based-$TAG-$_short.tar.gz"
	_base="shmenu-line-based-$TAG"

	_tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/shmenu-release.XXXXXX") \
		|| die 'cannot create a temporary directory'
	_tree="$_tmpdir/$_base"
	sh "$ROOT/scripts/line-based.sh" --out "$_tree" --ref "$_sha" \
		|| die 'failed to generate the line-based tree'

	if test "$TEST" = yes
	then
		command -v bash >/dev/null 2>&1 \
			|| die 'bash is required to test the generated tree (use --no-test)'
		( cd "$_tree" && sh tests/run_tests.sh --unit bash ) >/dev/null 2>&1 \
			|| die 'the generated line-based tree failed its unit tests'
	fi

	_mtime=$(git log -1 --format=%ct "$_sha") \
		|| die "cannot read the commit time of $_sha"
	tar -C "$_tmpdir" --sort=name --mtime="@$_mtime" --owner=0 --group=0 \
		--numeric-owner --format=gnu -cf - "$_base" \
		| gzip -9n > "$_out" \
		|| die 'failed to archive the generated tree (is tar GNU tar?)'
	test -s "$_out" || die 'empty archive for line-based'
	printf '%s\t%s\t%s\n' line-based "$_sha" "$_out" >> "$_rows"
}

case $FLAVORS in
	both)       build_flavor main "$MAIN_REF"
	            if test "$LINE_MODE" = ref
	            then build_flavor line-based "$LINE_REF"
	            else build_line_from_main
	            fi ;;
	main)       build_flavor main "$MAIN_REF" ;;
	line-based) if test "$LINE_MODE" = ref
	            then build_flavor line-based "$LINE_REF"
	            else build_line_from_main
	            fi ;;
esac

# SHA256SUMS over the archives, in the output directory.
(
	cd "$OUT" || exit 1
	_hash shmenu-*-"$TAG"-*.tar.gz > SHA256SUMS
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
	if test "$LINE_MODE" = from-main && test "$FLAVORS" != main
	then
		printf '\nThe `line-based` archive is generated from `main` by\n'
		printf '`scripts/line-based.sh`; its commit is the source commit.\n'
	fi
	printf '\nChecksums: `SHA256SUMS`.\n'
} > "$OUT/RELEASE.md"

exit 0
