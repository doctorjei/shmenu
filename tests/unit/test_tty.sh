#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for tty.sh's terminal-mode primitives, shared by tui.sh and
# raw.sh. A stub stty records the calls instead of touching the terminal.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
_tuish_src_dir="$TESTS_DIR/../src"
. "$TESTS_DIR/lib/test_framework.sh"

_stty_log=''
stty ()
{
	_stty_log="${_stty_log}|$*"
	case "$1" in
		-g) printf 'saved-state';;
	esac
	return 0
}

. "$_tuish_src_dir/compat.sh"
. "$_tuish_src_dir/tty.sh"

printf 'Unit tests: tty.sh terminal-mode primitives\n'

_tuish_tty_save
assert_eq "$_tuish_tty_saved" 'saved-state' 'tty: save captures stty -g'

_stty_log=''
_tuish_tty_raw
case "$_stty_log" in
	*'raw -echo'*) _ok=0;;
	*) _ok=1;;
esac
assert_eq "$_ok" 0 'tty: raw applies the standard flag set'

case "$_stty_log" in
	*discard*) _ok=0;;
	*) _ok=1;;
esac
assert_eq "$_ok" 0 'tty: raw applies the best-effort discard'

_stty_log=''
_tuish_tty_restore 'explicit-state'
assert_eq "$_stty_log" '|explicit-state' 'tty: restore prefers the explicit snapshot'

_stty_log=''
_tuish_tty_saved='fallback-state'
_tuish_tty_restore ''
assert_eq "$_stty_log" '|fallback-state' 'tty: restore falls back to the saved state'

_stty_log=''
_tuish_tty_saved=''
stty ()
{
	_stty_log="${_stty_log}|$*"
	case "$1" in
		sane) printf 'sane-called';;
	esac
	return 0
}
_tuish_tty_restore ''
case "$_stty_log" in
	*sane*) _ok=0;;
	*) _ok=1;;
esac
assert_eq "$_ok" 0 'tty: restore falls back to stty sane'

test_summary
