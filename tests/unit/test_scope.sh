#!/bin/sh

# SPDX-FileCopyrightText: 2026 Alexandre Gomes Gaigalas <alganet@gmail.com>
#
# SPDX-License-Identifier: ISC

# Unit tests: a framework local must STAY LOCAL.
#
# On ksh93 `local` is an alias for `typeset`, and typeset does not create a local variable
# in a POSIX `f () { ... }` function — only in a ksh-style `function f { ... }` one. Every
# function in this toolkit is POSIX-style. So without compat.sh's tuish_fnfix, every `local`
# in tuish declares a GLOBAL, and a framework helper's scratch variable silently overwrites
# whatever the caller happened to name the same way.
#
# These tests call the real framework functions with callers whose variables carry the same
# names, and assert they come back untouched. They pass trivially on bash/zsh/mksh/busybox
# (where `local` works); on ksh93 they are the whole ballgame.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
_tuish_src_dir="$TESTS_DIR/../src"
. "$TESTS_DIR/lib/test_framework.sh"

. "${_tuish_src_dir}/compat.sh"
. "${_tuish_src_dir}/ord.sh"
. "${_tuish_src_dir}/str.sh"
. "${_tuish_src_dir}/palette.sh"
. "${_tuish_src_dir}/box.sh"
. "${_tuish_src_dir}/prompt.sh"
. "${_tuish_src_dir}/form.sh"
. "${_tuish_src_dir}/progress.sh"

printf 'Unit tests: framework locals stay local\n'

_tuish_out () { :; }

# The fixup normally runs from init; invoke it directly: this is exactly what an app gets.
tuish_fnfix

# ─── str.sh: the repetition primitive (_rp_s / _rp_n) ─────────────────────────
_rp_s='mine' _rp_n=7
tuish_str_repeat 'x' 3
assert_eq "$_rp_s" 'mine' "str_repeat leaves the caller's _rp_s alone"
assert_eq "$_rp_n" '7'    "... and _rp_n"
assert_eq "$TUISH_SREPEATED" 'xxx' "... and still repeats"

# ─── form.sh: section and prose locals (_fs_* / _fw_*) ────────────────────────
_fs_name='mine' _fw_text='mine-too'
tuish_section 'Network' >/dev/null
assert_eq "$_fs_name" 'mine' "section leaves the caller's _fs_name alone"
tuish_explain 'alpha beta gamma' >/dev/null
assert_eq "$_fw_text" 'mine-too' "explain leaves the caller's _fw_text alone"

# ─── progress.sh: line and block locals (_tp_* / _tb_*) ───────────────────────
_tp_n='mine' _tb_edge='mine-too'
tuish_progress_line 40 50 'label' '  50%'
assert_eq "$_tp_n" 'mine' "progress_line leaves the caller's _tp_n alone"
tuish_progress_block_begin marks 'x' '' 20 >/dev/null
assert_eq "$_tb_edge" 'mine-too' "block_begin leaves the caller's _tb_edge alone"
tuish_progress_block_finish >/dev/null

# ─── The general contract ─────────────────────────────────────────────────────
# Common short names an app is likely to use for a loop or a count. None of them is
# reserved, and none of them may be touched.

_i=11 _c=12 _n=16 _row=17
tuish_box 'ns' >/dev/null
tuish_box_row 10 'x' >/dev/null
tuish_box_bottom 10
tuish_progress_line 30 25 'x' '  25%'
assert_eq "$_i"   "11" "a framework call leaves the caller's _i alone"
assert_eq "$_c"   "12" "... _c"
assert_eq "$_n"   "16" "... _n"
assert_eq "$_row" "17" "... _row"

# ─── The name-passing idiom must still work ───────────────────────────────────
# str.sh reads a variable NAME the caller hands it (docs/str.md — asking a question must not
# cost a fork). ksh-style functions are STATICALLY scoped, so a converted callee could not
# see the name it was given; that is why str.sh is on tuish_fnfix's skip list. Prove the
# idiom survives — including from inside a function, which is the case that broke.

_probe_str () {
	local _t='hello'
	tuish_str_width _t
	test "$TUISH_SWIDTH" -eq 5
}
_probe_str && assert_eq "1" "1" "str_width still reads a caller's LOCAL by name"
_probe_str || assert_eq "0" "1" "str_width still reads a caller's LOCAL by name"

_wide='中文'
tuish_str_width _wide
assert_eq "$TUISH_SWIDTH" "4" "... and still measures wide characters correctly"

test_summary
