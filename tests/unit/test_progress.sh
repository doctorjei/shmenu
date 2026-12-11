#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for the line-layer progress bar: repaint-line geometry and the
# append-block state machine.  Everything is a string; no tty, no timers.
# The block runs in ASCII mode for readable expectations unless a test is
# specifically about the glyph pairs.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
. "$TESTS_DIR/lib/test_framework.sh"

_tuish_src_dir="$TESTS_DIR/../src"
. "$_tuish_src_dir/compat.sh"
tuish_need progress
tuish_fnfix

_tmp="${TMPDIR:-/tmp}/shmenu-test-progress.$$"
trap 'rm -f "$_tmp"' 0

# Run a function in THIS shell, appending to the capture file (globals such as
# the block state and TUISH_PROGRESS_COLS must survive the call).
_run () { "$@" >>"$_tmp"; }
_clear () { : >"$_tmp"; }
_rep () { _tuish_repeat "$1" "$2"; printf '%s' "$_tuish_rep"; }

printf 'Unit tests: line-layer progress (line + block)\n'

# ─── Repaint line: geometry ──────────────────────────────────────
# width 20: 2 indent + 'dl' + 2 + n + tail(5)  ->  n = 9
tuish_progress_line 20 50 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  ▓▓▓▓░░░░░  50%" 'line: half filled'
# 9 * 50 / 100 = 4 (floor)
tuish_progress_line 20 0 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  ░░░░░░░░░  50%" 'line: empty bar'
tuish_progress_line 20 100 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  ▓▓▓▓▓▓▓▓▓  50%" 'line: full bar'

tuish_progress_line 19 50 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  ▓▓▓▓░░░░  50%" 'line: n = MIN is drawn'

tuish_progress_line 15 50 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  50%" 'line: n < MIN drops the bar'
tuish_progress_line 0 50 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  50%" 'line: zero width drops the bar'

# Cap at MAX.
tuish_progress_line 100 100 '' ''
assert_eq "$TUISH_PROGRESS_LINE" "    $(_rep '▓' 40)" 'line: capped at MAX 40'
TUISH_PROGRESS_MAX=10
tuish_progress_line 100 100 '' ''
assert_eq "$TUISH_PROGRESS_LINE" "    $(_rep '▓' 10)" 'line: custom MAX'
TUISH_PROGRESS_MAX=40

# Empty indent.
TUISH_PROGRESS_INDENT=''
tuish_progress_line 20 50 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "dl  ▓▓▓▓▓░░░░░░  50%" 'line: no indent'
TUISH_PROGRESS_INDENT='  '

# Wide (CJK) label: 4 display columns.
tuish_progress_line 21 50 '日本' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  日本  ▓▓▓▓░░░░  50%" 'line: display width label'

# Percent validation and clamping.
tuish_progress_line 20 150 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  ▓▓▓▓▓▓▓▓▓  50%" 'line: percent clamped to 100'
tuish_progress_line 20 abc 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  ░░░░░░░░░  50%" 'line: non-integer percent reads 0'
tuish_progress_line 20 -5 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  ░░░░░░░░░  50%" 'line: negative percent reads 0'
tuish_progress_line 20 050 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  ▓▓▓▓░░░░░  50%" 'line: leading zeros accepted'

# Backends.
tuish_progress_backend ascii
assert_eq "$TUISH_PROGRESS_FILL" '#' 'backend: ascii fill'
assert_eq "$TUISH_PROGRESS_EMPTY" '-' 'backend: ascii empty'
tuish_progress_line 20 50 'dl' '  50%'
assert_eq "$TUISH_PROGRESS_LINE" "  dl  ####-----  50%" 'line: ascii glyphs'
tuish_progress_backend unicode
assert_eq "$TUISH_PROGRESS_FILL" '▓' 'backend: unicode fill'
assert_eq "$TUISH_PROGRESS_EMPTY" '░' 'backend: unicode empty'
tuish_progress_backend bogus
assert_eq "$TUISH_PROGRESS_FILL" '▓' 'backend: unknown falls back to unicode'

# ─── Repaint line: draw helper ───────────────────────────────────
TUISH_PROGRESS_REPAINT=0
tuish_progress_draw 20 50 'dl' '  50%' >"$_tmp"
assert_eq "$(cat "$_tmp")" "  dl  ▓▓▓▓░░░░░  50%" 'draw: newline mode prints the line'
set -- $(wc -l <"$_tmp")
assert_eq "$1" "1" 'draw: newline mode terminates with one newline'

TUISH_PROGRESS_REPAINT=1
TUISH_PROGRESS_ERASE=1
tuish_progress_draw 20 50 'dl' '  50%' >"$_tmp"
_exp=$(printf '\r%s\033[K' "  dl  ▓▓▓▓░░░░░  50%")
assert_eq "$(cat "$_tmp")" "$_exp" 'draw: repaint in place, erase to end of line'

TUISH_PROGRESS_ERASE=0
tuish_progress_draw 100 100 'dl' '' >"$_tmp"
_exp=$(printf '\r%s%s' "  dl  $(_rep '▓' 40)" "$(_rep ' ' 54)")
assert_eq "$(cat "$_tmp")" "$_exp" 'draw: ERASE=0 space-pads to WIDTH'

TUISH_PROGRESS_REPAINT=not-a-flag
tuish_progress_draw 20 50 'dl' '  50%' >"$_tmp"
assert_eq "$(cat "$_tmp")" "  dl  ▓▓▓▓░░░░░  50%" 'draw: invalid REPAINT means newline'

# Caller text is not a printf format: % and \ survive literally.
TUISH_PROGRESS_REPAINT=0
tuish_progress_draw 30 50 '50%' ' \x' >"$_tmp"
assert_eq "$(cat "$_tmp")" "  50%  ▓▓▓▓▓▓▓▓▓▓░░░░░░░░░░ \x" 'draw: percent and backslash are literal'
TUISH_PROGRESS_REPAINT=1
TUISH_PROGRESS_ERASE=1

# ─── Append block: marks ─────────────────────────────────────────
tuish_progress_backend ascii
_clear
_run tuish_progress_block_begin marks 'pull' '(6.0 GiB)'
assert_eq "$(cat "$_tmp")" "  pull$(_rep ' ' 39)(6.0 GiB)
  [" 'block: header tag right-aligned to EDGE, then "["'
assert_eq "$_tuish_progress_blk_col" "3" 'block: column after the opening bracket'
assert_eq "$_tuish_progress_blk_edge" "54" 'block: default EDGE = indent + 50 + 2'

_clear
_run tuish_progress_block_mark 10
assert_eq "$(cat "$_tmp")" "$(_rep '#' 10)" 'block: ten marks'
_clear
_run tuish_progress_block_mark 10
assert_eq "$(cat "$_tmp")" "" 'block: a repeated mark emits nothing'
_clear
_run tuish_progress_block_mark 60
assert_eq "$(cat "$_tmp")" "$(_rep '#' 40)
   $(_rep '#' 10)" 'block: row break at 50 with the one-space prefix'
_clear
_run tuish_progress_block_mark 100
assert_eq "$(cat "$_tmp")" "$(_rep '#' 40)]" 'block: final row closes with "]"'
assert_eq "$_tuish_progress_blk_col" "54" 'block: 100 marks close on EDGE'

_clear
_run tuish_progress_block_finish
assert_eq "$(cat "$_tmp")" "" 'block: finish after a closed bar prints nothing'
assert_eq "$TUISH_PROGRESS_COLS" "54" 'block: finish reports the stop column'
_clear
_run tuish_progress_block_finish
assert_eq "$TUISH_PROGRESS_COLS" "54" 'block: finish is idempotent'
_clear
_run tuish_progress_block_mark 100
assert_eq "$(cat "$_tmp")" "" 'block: marks after finish are no-ops'

# Early finish closes the bracket.
_clear
_run tuish_progress_block_begin marks 'x' '' 20
assert_eq "$(cat "$_tmp")" "  x$(_rep ' ' 17)
  [" 'block: EDGE argument honored'
_clear
_run tuish_progress_block_mark 10
_clear
_run tuish_progress_block_finish
assert_eq "$(cat "$_tmp")" "]" 'block: early finish closes the bracket'
assert_eq "$TUISH_PROGRESS_COLS" "14" 'block: early finish column'

# Percent validation in marks.
_clear
_run tuish_progress_block_begin marks 'x' '' 20
_clear
_run tuish_progress_block_mark 150
assert_eq "$(cat "$_tmp")" "$(_rep '#' 50)
   $(_rep '#' 50)]" 'block: mark clamps 150 to 100'
_clear
_run tuish_progress_block_finish
assert_eq "$TUISH_PROGRESS_COLS" "54" 'block: mark 100 then finish column'
_clear
_run tuish_progress_block_begin marks 'x' '' 20
_clear
_run tuish_progress_block_mark abc
assert_eq "$(cat "$_tmp")" "" 'block: non-integer mark emits nothing'

# The fill glyph is read at call time.
_clear
_run tuish_progress_block_begin marks 'x' '' 20
TUISH_PROGRESS_FILL='@'
_clear
_run tuish_progress_block_mark 3
assert_eq "$(cat "$_tmp")" '@@@' 'block: fill glyph read at call time'
tuish_progress_backend ascii

# A tag containing % is literal in the header.
_clear
_run tuish_progress_block_begin marks 'x' '100%' 20
assert_eq "$(cat "$_tmp")" "  x$(_rep ' ' 13)100%
  [" 'block: percent in tag is literal'

# ─── Append block: dots ──────────────────────────────────────────
# EDGE 12, indent 2: the first row starts at column 3.
_clear
_run tuish_progress_block_begin dots 'w' '?' 12
assert_eq "$(cat "$_tmp")" "  w$(_rep ' ' 8)?
  [" 'dots: header'
_clear
_run tuish_progress_block_dot
assert_eq "$(cat "$_tmp")" "." 'dots: plain dot'
_clear
_run tuish_progress_block_dot 'x'
assert_eq "$(cat "$_tmp")" ".$(_rep ' ' 4)(x)" 'dots: annotation right-aligned to EDGE'
assert_eq "$_tuish_progress_blk_col" "12" 'dots: annotated row ends on EDGE'
_clear
_run tuish_progress_block_dot
assert_eq "$(cat "$_tmp")" "
   ." 'dots: a closed row continues on a new row'

# A dot that no longer fits wraps by itself.
_clear
_run tuish_progress_block_begin dots 'w' '?' 12
_clear
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
assert_eq "$(cat "$_tmp")" "........." 'dots: nine dots fill the row to EDGE'
_clear
_run tuish_progress_block_dot
assert_eq "$(cat "$_tmp")" "
   ." 'dots: the tenth dot wraps'

# An annotation reserves its own room.
_clear
_run tuish_progress_block_begin dots 'w' '?' 12
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_clear
_run tuish_progress_block_dot 'abc'
assert_eq "$(cat "$_tmp")" "
   .   (abc)" 'dots: annotation too wide for the row wraps the dot first'

# Final annotation: square brackets, fresh row when the last row was closed.
_clear
_run tuish_progress_block_begin dots 'w' '?' 12
_run tuish_progress_block_dot 'x'
_clear
_run tuish_progress_block_finish 'z'
assert_eq "$(cat "$_tmp")" "
   $(_rep ' ' 6)[z]" 'dots: final annotation closes the block in square brackets'
assert_eq "$TUISH_PROGRESS_COLS" "12" 'dots: finish reports EDGE'
_clear
_run tuish_progress_block_finish 'q'
assert_eq "$(cat "$_tmp")" "" 'dots: finish is idempotent'
assert_eq "$TUISH_PROGRESS_COLS" "12" 'dots: idempotent finish keeps the column'

# Finish without an annotation leaves the dots row open and reports its column.
_clear
_run tuish_progress_block_begin dots 'w' '?' 12
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_run tuish_progress_block_dot
_clear
_run tuish_progress_block_finish
assert_eq "$(cat "$_tmp")" "" 'dots: bare finish prints nothing'
assert_eq "$TUISH_PROGRESS_COLS" "6" 'dots: bare finish column'

# Finish with an annotation on an open row right-aligns without a newline.
_clear
_run tuish_progress_block_begin dots 'w' '?' 12
_run tuish_progress_block_dot
_clear
_run tuish_progress_block_finish 'z'
assert_eq "$(cat "$_tmp")" "$(_rep ' ' 5)[z]" 'dots: final annotation on an open row'
assert_eq "$TUISH_PROGRESS_COLS" "12" 'dots: open-row final annotation column'

# Unknown MODE falls back to marks.
_clear
_run tuish_progress_block_begin bogus 'w' '?' 12
_clear
_run tuish_progress_block_mark 2
_clear
_run tuish_progress_block_finish
assert_eq "$(cat "$_tmp")" "]" 'block: unknown MODE is marks'

# Calls after finish (no open block) are no-ops.
_before=$TUISH_PROGRESS_COLS
_clear
_run tuish_progress_block_mark 50
_run tuish_progress_block_dot
_run tuish_progress_block_finish
assert_eq "$(cat "$_tmp")" "" 'block: mark/dot/finish on a closed block do nothing'
assert_eq "$TUISH_PROGRESS_COLS" "$_before" 'block: a closed block keeps its column'

test_summary
