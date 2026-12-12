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

assert_eq "${_tuish_stty:-0}" 1 'tty: stty probe accepts the working stub'

# The probe must reject a stty that cannot set raw mode on stdin (the wasi-sh
# case: the applet exists, the ioctl fails). Fresh shell, failing stub.
_pt=$( (
	_tuish_src_dir="$TESTS_DIR/../src"
	. "$_tuish_src_dir/compat.sh"
	stty () { return 1; }
	unset _tuish_tty_loaded _tuish_stty 2>/dev/null || :
	. "$_tuish_src_dir/tty.sh"
	printf '%s' "${_tuish_stty:-x}"
) )
assert_eq "$_pt" 0 'tty: stty probe rejects a non-working stty'

# The fnfix skip list is matched as *" $name "*, so every entry must be
# delimited by a space on BOTH sides. A missing trailing space silently
# converts the last appended name (tuish_run) to a ksh-style function, whose
# scope discards WINCH while it blocks in read — a dropped resize.
_skip_ok=1
for _tuish_skip_name in \
	_tuish_fnfix _tuish_byte_val _tuish_char_byte_off \
	tuish_str_char tuish_str_left tuish_str_len tuish_str_pad \
	tuish_str_right tuish_str_width tuish_str_window \
	tuish_init _tuish_device_init _tuish_init_term tuish_fini tuish_run
do
	case "$_tuish_fnfix_skip" in
		*" $_tuish_skip_name "*) ;;
		*) _skip_ok=0 ;;
	esac
done
assert_eq "$_skip_ok" 1 'tty: every fnfix skip name is space-delimited'

# ─── dd tier: buffered byte reader ──────────────────────────────
# The sentinel must keep a trailing newline that a command substitution
# would otherwise strip.
dd () { printf 'ab\n'; }
_tuish_dd_buf=''
_tuish_dd_fill
assert_eq "$_tuish_dd_buf" "ab
" 'tty: dd fill preserves a trailing newline'

# Drain a preloaded buffer one byte at a time; an empty dd ends the loop.
dd () { :; }
_tuish_dd_buf=$(printf 'ab\ncd')
_got=''
while _tuish_dd_byte
do _got="${_got}${_tuish_byte}"
done
assert_eq "$_got" 'ab
cd' 'tty: dd byte reader drains the buffer in order'

# Multibyte input is delivered as its UTF-8 bytes, reconstructing the text.
_tuish_dd_buf=$(printf '\346\227\245')
_got=''
while _tuish_dd_byte
do _got="${_got}${_tuish_byte}"
done
assert_eq "$_got" "$(printf '\346\227\245')" 'tty: dd byte reader round-trips UTF-8 bytes'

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
