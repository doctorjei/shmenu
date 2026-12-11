#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for the line-based box builder. Widths are display columns, not
# bytes, so a CJK glyph occupies two of its interior columns.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
. "$TESTS_DIR/lib/test_framework.sh"

_tuish_src_dir="$TESTS_DIR/../src"
. "$_tuish_src_dir/compat.sh"
tuish_need box
tuish_fnfix

printf 'Unit tests: line-based box (display width)\n'

_tuish_repeat '─' 5; _f5=$_tuish_rep
tuish_box_top 5
assert_eq "$TUISH_BOX_LINE" "┌${_f5}┐" 'box: top border'

# "日本" is four display columns; a 10-column interior leaves six spaces.
_tuish_repeat ' ' 6; _s6=$_tuish_rep
tuish_box_row 10 '日本'
assert_eq "$TUISH_BOX_LINE" "│日本${_s6}│" 'row: CJK pads by display width'

_tuish_repeat ' ' 3; _s3=$_tuish_rep
tuish_box_row 10 '日本' center
assert_eq "$TUISH_BOX_LINE" "│${_s3}日本${_s3}│" 'row: centered CJK'

_tuish_repeat ' ' 7; _s7=$_tuish_rep
tuish_box_row 10 'abc' right
assert_eq "$TUISH_BOX_LINE" "│${_s7}abc│" 'row: right alignment'

# Latin accented is one display column even though it is two bytes.
tuish_box_row 4 'é'
assert_eq "$TUISH_BOX_LINE" "│é${_s3}│" 'row: narrow non-ASCII is one column'

_tuish_repeat '─' 6; _f6=$_tuish_rep
_tuish_repeat ' ' 3; _s3=$_tuish_rep
tuish_box 'a' '日本'
assert_eq "$TUISH_BOX" "┌${_f6}┐
│ a${_s3} │
│ 日本 │
└${_f6}┘" 'box: auto width across mixed lines'

tuish_box_backend ascii
_tuish_repeat '-' 3; _f3=$_tuish_rep
tuish_box_top 3
assert_eq "$TUISH_BOX_LINE" "+${_f3}+" 'box: ASCII top border'
_tuish_repeat ' ' 3; _s3=$_tuish_rep
tuish_box_row 4 'x'
assert_eq "$TUISH_BOX_LINE" "|x${_s3}|" 'row: ASCII padding'
tuish_box_backend unicode

test_summary
