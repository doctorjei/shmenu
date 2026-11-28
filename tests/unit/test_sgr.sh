#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for sgr.sh: SGR writers, color grammar, style, seq builders, and
# the output sink (direct through _tuish_out without tui, buffered through
# _tuish_write when that already exists at source time).

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
_tuish_src_dir="$TESTS_DIR/../src"
. "$TESTS_DIR/lib/test_framework.sh"

. "$_tuish_src_dir/compat.sh"
. "$_tuish_src_dir/ord.sh"
. "$_tuish_src_dir/sgr.sh"

_tmp="${TMPDIR:-/tmp}/shmenu-test-sgr.$$"
trap 'rm -f "$_tmp"' 0
_esc=$(printf '\033')

printf 'Unit tests: sgr.sh writers and sequence builders\n'

tuish_sgr 7 >"$_tmp";          assert_eq "$(cat "$_tmp")" "${_esc}[7m"   "sgr: emit sequence"
tuish_sgr_reset >"$_tmp";      assert_eq "$(cat "$_tmp")" "${_esc}[0m"   "sgr: reset"
tuish_bold >"$_tmp";           assert_eq "$(cat "$_tmp")" "${_esc}[1m"   "sgr: bold"
tuish_dim >"$_tmp";            assert_eq "$(cat "$_tmp")" "${_esc}[2m"   "sgr: dim"
tuish_italic >"$_tmp";         assert_eq "$(cat "$_tmp")" "${_esc}[3m"   "sgr: italic"
tuish_underline >"$_tmp";      assert_eq "$(cat "$_tmp")" "${_esc}[4m"   "sgr: underline"
tuish_blink >"$_tmp";          assert_eq "$(cat "$_tmp")" "${_esc}[5m"   "sgr: blink"
tuish_reverse >"$_tmp";        assert_eq "$(cat "$_tmp")" "${_esc}[7m"   "sgr: reverse"
tuish_strikethrough >"$_tmp";  assert_eq "$(cat "$_tmp")" "${_esc}[9m"   "sgr: strikethrough"

tuish_fg 1 >"$_tmp";           assert_eq "$(cat "$_tmp")" "${_esc}[31m"  "sgr: fg basic"
tuish_fg 9 >"$_tmp";           assert_eq "$(cat "$_tmp")" "${_esc}[91m"  "sgr: fg bright"
tuish_fg 196 >"$_tmp";         assert_eq "$(cat "$_tmp")" "${_esc}[38;5;196m" "sgr: fg 256"
tuish_fg 1:2:3 >"$_tmp";       assert_eq "$(cat "$_tmp")" "${_esc}[38;2;1;2;3m" "sgr: fg truecolor"
tuish_fg default >"$_tmp";     assert_eq "$(cat "$_tmp")" "${_esc}[39m"  "sgr: fg default"
tuish_bg 2 >"$_tmp";           assert_eq "$(cat "$_tmp")" "${_esc}[42m"  "sgr: bg basic"
tuish_bg 10 >"$_tmp";          assert_eq "$(cat "$_tmp")" "${_esc}[102m" "sgr: bg bright"
tuish_bg default >"$_tmp";     assert_eq "$(cat "$_tmp")" "${_esc}[49m"  "sgr: bg default"

tuish_style bold fg=2 bg=1 >"$_tmp"
assert_eq "$(cat "$_tmp")" "${_esc}[0;1;32;41m" "sgr: combined style"

tuish_fg_seq 2
assert_eq "$TUISH_SEQ" "${_esc}[32m" "seq: fg"
tuish_bg_seq 3
assert_eq "$TUISH_SEQ" "${_esc}[43m" "seq: bg"
tuish_sgr_seq '1;4'
assert_eq "$TUISH_SEQ" "${_esc}[1;4m" "seq: sgr"
tuish_sgr_reset_seq
assert_eq "$TUISH_SEQ" "${_esc}[0m" "seq: reset"
tuish_style_seq bold bg=1
assert_eq "$TUISH_SEQ" "${_esc}[0;1;41m" "seq: style"

assert_eq "$_tuish_sgr_loaded" 1 "sgr: load guard set"

# Sink selection: with _tuish_write present before source, writes are buffered.
_cap=''
if (
	_tuish_sgr_loaded=''
	_tuish_write () { _cap=$(printf "$1"); }
	. "$_tuish_src_dir/sgr.sh"
	tuish_sgr 7
	test "$_cap" = "${_esc}[7m"
); then _sink=0; else _sink=1; fi
assert_eq "$_sink" 0 "sgr: uses _tuish_write when already sourced"

test_summary
