#!/bin/sh

# SPDX-FileCopyrightText: 2026 Alexandre Gomes Gaigalas <alganet@gmail.com>
#
# SPDX-License-Identifier: ISC

# Unit test: tuish leaves NOTHING in a caller's namespace.
#
# compat.sh's tuish_fnfix makes `local` mean local on ksh93, but it cannot cover everything:
# a handful of functions must stay POSIX (the skip list — the string readers that dereference
# a caller-supplied NAME), and a handful run at SOURCE time, before the fixup exists to be
# applied. On ksh their locals are globals, permanently.
#
# That is survivable only if every one of them lives inside a name tuish owns. This asserts
# the perimeter: source the line layer, snapshot the variables, exercise a representative
# slice of the API, and diff. Anything new that is not tuish's own name is a leak.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
_tuish_src_dir="$TESTS_DIR/../src"
. "$TESTS_DIR/lib/test_framework.sh"

# A BEFORE/AFTER diff done in-shell. No temp files and no `comm`: this runs on five shells,
# and a unit test that needs a writable /tmp is a portability bug waiting to happen.
_ns_names () { set | grep '^[A-Za-z_][A-Za-z0-9_]*=' | sed 's/=.*//' | sort -u | tr '\n' ' '; }

# Snapshot BEFORE tuish is sourced at all.
#
# That ordering is the whole point. Some of the leaks happen at SOURCE time — ord.sh builds
# its tables, palette.sh caches its ESC byte — and those lines run before tuish_fnfix exists
# to be applied to them, so their locals are globals on ksh no matter what. Snapshot after
# sourcing and they are already in the "before" set: invisible.
_ns_before=" $(_ns_names) "

. "${_tuish_src_dir}/compat.sh"
. "${_tuish_src_dir}/ord.sh"
. "${_tuish_src_dir}/str.sh"
. "${_tuish_src_dir}/palette.sh"
. "${_tuish_src_dir}/box.sh"
. "${_tuish_src_dir}/prompt.sh"
. "${_tuish_src_dir}/form.sh"
. "${_tuish_src_dir}/progress.sh"

printf 'Unit tests: namespace hygiene\n'

# Exercise the SHIPPED configuration: the fixup is part of what an app gets. Source-time
# leaks have already happened above and are in the before/after diff; this makes the
# exercised API run with the scoping an app actually has.
tuish_fnfix

_tuish_out () { :; }

# A representative slice: the string readers (which stay POSIX and so leak by construction
# on ksh), the builders, the palette roles, and the painters (output discarded).
_ns_probe='hello 中文 world'
tuish_str_width _ns_probe
tuish_str_window _ns_probe 1 5
tuish_str_len _ns_probe
tuish_str_pad _ns_probe 20
tuish_str_repeat 'ab' 3
tuish_box 'ns' >/dev/null
tuish_box_top 10
tuish_box_rule 10
tuish_box_row 10 'x'
palette_set note 3
palette_code heading >/dev/null
palette_wrap muted 'x' >/dev/null
tuish_section 'Network' >/dev/null
tuish_sub 'How?' >/dev/null
tuish_status_ok 'fine' >/dev/null
tuish_explain 'one two three' >/dev/null
tuish_banner 'Hi' >/dev/null
tuish_question_begin 'Pick' 'ab' ': ' 0
tuish_question_item a 'Alpha' 'first'
tuish_progress_backend ascii
tuish_progress_line 40 50 'label' '  50%'
tuish_progress_block_begin marks 'x' '' 20 >/dev/null
tuish_progress_block_mark 3
tuish_progress_block_finish >/dev/null

_ns_leaked=''
for _ns_v in $(_ns_names)
do
	case "$_ns_before" in *" $_ns_v "*) continue ;; esac                      # already existed
	case "$_ns_v" in _tuish*|TUISH_*|_TUISH_*|_palette_*|palette_*|PALETTE_*) continue ;; esac
	case "$_ns_v" in _ns_*|_np_*) continue ;; esac                                # this test's
	# compat.sh forces the C locale on purpose, and says so (docs/compatibility.md): every
	# string operation in the toolkit is byte-oriented. It saves the caller's originals in
	# _tuish_orig_* first. Declared, not leaked.
	#
	# COLUMNS/LINES are the SHELL's special variables: mksh materializes COLUMNS on the
	# first reference to it (form.sh reads it for the auto width), so it appears in the
	# diff without tuish assigning anything.
	case "$_ns_v" in LC_ALL|LC_CTYPE|COLUMNS|LINES) continue ;; esac
	_ns_leaked="${_ns_leaked}${_ns_leaked:+ }$_ns_v"
done

assert_eq "$_ns_leaked" "" "tuish leaves NOTHING outside its own namespace"

test_summary
