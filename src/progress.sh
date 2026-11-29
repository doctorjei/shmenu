# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Load guard: skip re-definition if already sourced (see tui.sh).
if test -n "${_tuish_progress_loaded:-}"; then return 0; fi
_tuish_progress_loaded=1

# Dependencies (auto-sourced): str (display width, _tuish_repeat).
tuish_need str

# src/progress.sh — line-based progress: a repaint line and an append block.
# Source after compat.sh.  Do not execute directly.
#
# The visual contract comes from droste's installer pull bar:
#
#   repaint line   <indent><label>  <fill…><empty…><tail>
#   append block   <indent><label><padding>(<size>)
#                  <indent>[
#                  <indent><fill>…            (one mark per percent, 50 a row)
#                  <indent> <fill>…]          (continuation rows)
#
# The line is stateless: a pure function of width, percent, label and tail.
# The block is one explicit state machine (one block at a time), because its
# ink is incremental.  Everything is printable output; the module never touches
# a tty, raw mode, cursor positioning or color.
#
# Configuration (read at call time):
#   TUISH_PROGRESS_INDENT       leading indent, default '  '; '' = none
#   TUISH_PROGRESS_FILL/EMPTY   bar glyphs, default Unicode ▓/░
#   TUISH_PROGRESS_MAX          bar cap in cells, default 40
#   TUISH_PROGRESS_MIN          narrowest drawable bar, default 8
#   TUISH_PROGRESS_MARKS_ROW    marks per block row, default 50
#   TUISH_PROGRESS_REPAINT      1/true/yes/on = \r in place; else newline
#   TUISH_PROGRESS_ERASE        1/true/yes/on = ESC[K after a repaint; else
#                               space-pad to the drawn width
#
# Public API:
#   tuish_progress_backend ascii|unicode        — select droste's glyph pairs
#   tuish_progress_line WIDTH PERCENT [LABEL] [TAIL]  -> TUISH_PROGRESS_LINE
#   tuish_progress_draw WIDTH PERCENT [LABEL] [TAIL]  — print, per REPAINT/ERASE
#   tuish_progress_block_begin MODE LABEL SIZE_TAG [EDGE]
#   tuish_progress_block_mark PERCENT
#   tuish_progress_block_dot [ANNOTATION]
#   tuish_progress_block_finish [ANNOTATION]    — sets TUISH_PROGRESS_COLS
#
# WIDTH is the drawn width in display columns.  EDGE is the right edge of the
# header tag and annotation area; it defaults to the column just past a full
# marks row (indent + MARKS_ROW + 2), so a 100-mark block closes exactly on it.

# ─── Configuration defaults ──────────────────────────────────────
# Assigned only when unset; an explicit empty value is preserved (an empty
# indent means no indent).
: "${TUISH_PROGRESS_INDENT=  }"
: "${TUISH_PROGRESS_FILL=▓}"
: "${TUISH_PROGRESS_EMPTY=░}"
: "${TUISH_PROGRESS_MAX=40}"
: "${TUISH_PROGRESS_MIN=8}"
: "${TUISH_PROGRESS_MARKS_ROW=50}"
: "${TUISH_PROGRESS_REPAINT=1}"
: "${TUISH_PROGRESS_ERASE=1}"

TUISH_PROGRESS_LINE=''
TUISH_PROGRESS_COLS=0

# ─── Block state ─────────────────────────────────────────────────
# done = 1 means "no open block"; finish is idempotent and every mark/dot on a
# finished block is a no-op.  col counts display columns on the current line.
_tuish_progress_blk_mode=''
_tuish_progress_blk_edge=0
_tuish_progress_blk_col=0
_tuish_progress_blk_marks=0
_tuish_progress_blk_rowmarks=0
_tuish_progress_blk_rowdots=0
_tuish_progress_blk_closed=0
_tuish_progress_blk_rowclosed=0
_tuish_progress_blk_done=1

tuish_progress_backend ()
{
	case "$1" in
		ascii)   TUISH_PROGRESS_FILL='#'; TUISH_PROGRESS_EMPTY='-';;
		unicode) TUISH_PROGRESS_FILL='▓'; TUISH_PROGRESS_EMPTY='░';;
		*)       TUISH_PROGRESS_FILL='▓'; TUISH_PROGRESS_EMPTY='░';;
	esac
}

# ─── Values, flags, configuration ────────────────────────────────

# _tuish_progress_num VALUE DEFAULT -> _tuish_pn
# Non-negative decimal integer; anything else falls back to DEFAULT.  Leading
# zeros are stripped so arithmetic never reads an octal literal.
_tuish_progress_num ()
{
	_tuish_pn=$2
	case "${1:-}" in
		''|*[!0-9]*) return 0;;
	esac
	_tuish_pn=$1
	while test ${#_tuish_pn} -gt 1 && test "$_tuish_pn" != "${_tuish_pn#0}"
	do _tuish_pn=${_tuish_pn#0}
	done
	return 0
}

# _tuish_progress_pct VALUE -> _tuish_pp (integer, clamped to 0..100)
_tuish_progress_pct ()
{
	_tuish_progress_num "${1:-}" 0
	_tuish_pp=$_tuish_pn
	if test $_tuish_pp -gt 100; then _tuish_pp=100; fi
	return 0
}

# _tuish_progress_on VALUE -> rc 0 for an on flag
_tuish_progress_on ()
{
	case "${1:-}" in
		1|true|yes|on) return 0;;
	esac
	return 1
}

# _tuish_progress_cfg -> the live configuration, normalized
#   _tuish_pc_indent/_tuish_pc_indent_w   fill/_fill_w   empty/_empty_w
#   _tuish_pc_max   _tuish_pc_min   _tuish_pc_row
_tuish_progress_cfg ()
{
	local _tuish_pc_h
	_tuish_pc_indent=${TUISH_PROGRESS_INDENT-'  '}
	_tuish_pc_fill=${TUISH_PROGRESS_FILL-'▓'}
	_tuish_pc_empty=${TUISH_PROGRESS_EMPTY-'░'}
	_tuish_pc_h=$_tuish_pc_indent
	tuish_str_width _tuish_pc_h; _tuish_pc_indent_w=$TUISH_SWIDTH
	_tuish_pc_h=$_tuish_pc_fill
	tuish_str_width _tuish_pc_h; _tuish_pc_fill_w=$TUISH_SWIDTH
	_tuish_pc_h=$_tuish_pc_empty
	tuish_str_width _tuish_pc_h; _tuish_pc_empty_w=$TUISH_SWIDTH
	_tuish_progress_num "${TUISH_PROGRESS_MAX:-}" 40; _tuish_pc_max=$_tuish_pn
	_tuish_progress_num "${TUISH_PROGRESS_MIN:-}" 8;  _tuish_pc_min=$_tuish_pn
	_tuish_progress_num "${TUISH_PROGRESS_MARKS_ROW:-}" 50; _tuish_pc_row=$_tuish_pn
	if test $_tuish_pc_row -lt 1; then _tuish_pc_row=50; fi
	return 0
}

# ─── Output ──────────────────────────────────────────────────────
# _tuish_out is a printf format (or `echo -ne` on mksh), so caller text must
# have its backslashes doubled and, for printf, its percents doubled.  This is
# tuish_print's POSIX sibling, without term.sh's buffering sink.
_tuish_progress_write ()
{
	local _tpw_rest=$1 _tpw_out='' _tpw_c
	while test -n "$_tpw_rest"
	do
		_tpw_c=${_tpw_rest%"${_tpw_rest#?}"}
		_tpw_rest=${_tpw_rest#?}
		case "$_tpw_c" in
			'\') _tpw_out="${_tpw_out}\\\\";;
			'%') if test $_tuish_printf -eq 1
			     then _tpw_out="${_tpw_out}%%"
			     else _tpw_out="${_tpw_out}%"
			     fi;;
			*) _tpw_out="${_tpw_out}${_tpw_c}";;
		esac
	done
	_tuish_out "$_tpw_out"
}

_tuish_progress_spaces ()
{
	_tuish_repeat ' ' "$1"
	_tuish_progress_write "$_tuish_rep"
}

# _tuish_progress_width TEXT -> _tuish_pw (display columns)
_tuish_progress_width ()
{
	_tuish_pw_h=$1
	tuish_str_width _tuish_pw_h
	_tuish_pw=$TUISH_SWIDTH
	return 0
}

# ─── Repaint line ────────────────────────────────────────────────
# tuish_progress_line WIDTH PERCENT [LABEL] [TAIL] -> TUISH_PROGRESS_LINE
#
# n = WIDTH - indent - 2 - label - tail, capped at MAX.  If n < MIN the bar is
# dropped and the line is <indent><label><tail>; the TAIL then supplies its own
# leading spaces.  Percent is clamped to 0..100; invalid input reads as 0.
tuish_progress_line ()
{
	local _tp_width _tp_label _tp_tail _tp_n _tp_filled _tp_bar
	_tuish_progress_num "${1:-}" 0
	_tp_width=$_tuish_pn
	_tuish_progress_pct "${2:-}"
	local _tp_pct=$_tuish_pp
	_tp_label=${3:-}
	_tp_tail=${4:-}
	_tuish_progress_cfg
	_tuish_progress_width "$_tp_label"
	local _tp_label_w=$_tuish_pw
	_tuish_progress_width "$_tp_tail"
	local _tp_tail_w=$_tuish_pw
	_tp_n=$(( _tp_width - _tuish_pc_indent_w - 2 - _tp_label_w - _tp_tail_w ))
	if test $_tp_n -ge $_tuish_pc_min
	then
		if test $_tp_n -gt $_tuish_pc_max; then _tp_n=$_tuish_pc_max; fi
		_tp_filled=$(( _tp_n * _tp_pct / 100 ))
		_tuish_repeat "$_tuish_pc_fill" "$_tp_filled"
		_tp_bar=$_tuish_rep
		_tuish_repeat "$_tuish_pc_empty" $(( _tp_n - _tp_filled ))
		TUISH_PROGRESS_LINE="${_tuish_pc_indent}${_tp_label}  ${_tp_bar}${_tuish_rep}${_tp_tail}"
	else
		TUISH_PROGRESS_LINE="${_tuish_pc_indent}${_tp_label}${_tp_tail}"
	fi
	return 0
}

# tuish_progress_draw WIDTH PERCENT [LABEL] [TAIL]
# Prints the line.  REPAINT: \r in place (then ESC[K or a space-pad to WIDTH);
# otherwise the line is printed on its own newline and ERASE is irrelevant.
tuish_progress_draw ()
{
	local _td_line _td_screen_w _td_pad
	tuish_progress_line "$@"
	_td_line=$TUISH_PROGRESS_LINE
	if _tuish_progress_on "${TUISH_PROGRESS_REPAINT:-1}"
	then
		_tuish_out '\r'
		_tuish_progress_write "$_td_line"
		if _tuish_progress_on "${TUISH_PROGRESS_ERASE:-1}"
		then _tuish_out '\033[K'
		else
			_tuish_progress_width "$_td_line"
			_tuish_progress_num "${1:-}" 0
			_td_screen_w=$_tuish_pn
			_td_pad=$(( _td_screen_w - _tuish_pw ))
			if test $_td_pad -gt 0; then _tuish_progress_spaces $_td_pad; fi
		fi
	else
		_tuish_progress_write "$_td_line"
		_tuish_out '\n'
	fi
	return 0
}

# ─── Append block ────────────────────────────────────────────────
# One block at a time.  begin prints the header and the opening "[", mark/dot
# emit only new ink, finish closes the block and records the column it stopped
# on in TUISH_PROGRESS_COLS so the caller can place its [OK]/[ERROR] tag.

_tuish_progress_blk_newrow ()
{
	_tuish_out '\n'
	_tuish_progress_write "${TUISH_PROGRESS_INDENT-'  '}"
	_tuish_progress_write ' '
	_tuish_progress_width "${TUISH_PROGRESS_INDENT-'  '}"
	_tuish_progress_blk_col=$(( _tuish_pw + 1 ))
	_tuish_progress_blk_rowmarks=0
	_tuish_progress_blk_rowdots=0
	_tuish_progress_blk_rowclosed=0
	return 0
}

# tuish_progress_block_begin MODE LABEL SIZE_TAG [EDGE]
# MODE is marks (size known) or dots (unknown total; anything else = marks).
# EDGE defaults to indent + MARKS_ROW + 2.  The header tag is right-aligned to
# it; when the label and tag together overflow, the gap is what gives.
tuish_progress_block_begin ()
{
	local _tb_mode _tb_label _tb_tag _tb_edge _tb_pad _tb_tag_w
	case "${1:-}" in
		dots) _tb_mode=dots;;
		*)    _tb_mode=marks;;
	esac
	_tb_label=${2:-}
	_tb_tag=${3:-}
	_tuish_progress_cfg
	if test $# -ge 4
	then
		_tuish_progress_num "$4" 0
		_tb_edge=$_tuish_pn
	else
		_tb_edge=0
	fi
	if test $_tb_edge -lt 1
	then _tb_edge=$(( _tuish_pc_indent_w + _tuish_pc_row + 2 ))
	fi
	if test $_tb_edge -lt $(( _tuish_pc_indent_w + 1 ))
	then _tb_edge=$(( _tuish_pc_indent_w + 1 ))
	fi

	_tuish_progress_write "$_tuish_pc_indent"
	_tuish_progress_write "$_tb_label"
	_tuish_progress_width "$_tb_tag"
	_tb_tag_w=$_tuish_pw
	_tuish_progress_width "$_tb_label"
	_tb_pad=$(( _tb_edge - _tuish_pc_indent_w - _tuish_pw - _tb_tag_w ))
	if test $_tb_pad -lt 0; then _tb_pad=0; fi
	_tuish_progress_spaces $_tb_pad
	_tuish_progress_write "$_tb_tag"
	_tuish_out '\n'
	_tuish_progress_write "$_tuish_pc_indent"
	_tuish_progress_write '['

	_tuish_progress_blk_mode=$_tb_mode
	_tuish_progress_blk_edge=$_tb_edge
	_tuish_progress_blk_col=$(( _tuish_pc_indent_w + 1 ))
	_tuish_progress_blk_marks=0
	_tuish_progress_blk_rowmarks=0
	_tuish_progress_blk_rowdots=0
	_tuish_progress_blk_closed=0
	_tuish_progress_blk_rowclosed=0
	_tuish_progress_blk_done=0
	return 0
}

# tuish_progress_block_mark PERCENT
# Emits only the marks not yet printed: one per percent, MARKS_ROW to a row
# (continuation rows carry the one-space structural prefix), then "]".
tuish_progress_block_mark ()
{
	local _tm_target
	if test $_tuish_progress_blk_done -eq 1; then return 0; fi
	if test $_tuish_progress_blk_closed -eq 1; then return 0; fi
	_tuish_progress_pct "${1:-}"
	_tm_target=$_tuish_pp
	_tuish_progress_cfg
	while test $_tuish_progress_blk_marks -lt $_tm_target
	do
		if test $_tuish_progress_blk_rowmarks -ge $_tuish_pc_row
		then
			_tuish_progress_blk_newrow
		fi
		_tuish_progress_write "$_tuish_pc_fill"
		_tuish_progress_blk_marks=$(( _tuish_progress_blk_marks + 1 ))
		_tuish_progress_blk_rowmarks=$(( _tuish_progress_blk_rowmarks + 1 ))
		_tuish_progress_blk_col=$(( _tuish_progress_blk_col + _tuish_pc_fill_w ))
	done
	if test $_tuish_progress_blk_marks -ge 100 && test $_tuish_progress_blk_closed -eq 0
	then
		_tuish_progress_write ']'
		_tuish_progress_blk_closed=1
		_tuish_progress_blk_col=$(( _tuish_progress_blk_col + 1 ))
	fi
	return 0
}

# tuish_progress_block_dot [ANNOTATION]
# One minute-dot.  An ANNOTATION is wrapped in "(…)", right-aligned to EDGE,
# and closes the row; the next dot starts a continuation row.  A dot that no
# longer fits (with its annotation) wraps first.
tuish_progress_block_dot ()
{
	local _td_given=0 _td_ann='' _td_ann_w=0 _td_need=1 _td_pad
	if test $_tuish_progress_blk_done -eq 1; then return 0; fi
	if test $# -ge 1
	then
		_td_given=1
		_td_ann="($1)"
		_tuish_progress_width "$_td_ann"
		_td_ann_w=$_tuish_pw
	fi
	if test "$_tuish_progress_blk_rowclosed" -eq 1
	then _tuish_progress_blk_newrow
	fi
	if test $_td_given -eq 1
	then _td_need=$(( 1 + 1 + _td_ann_w ))
	fi
	if test $_tuish_progress_blk_rowdots -gt 0 && \
	   test $(( _tuish_progress_blk_col + _td_need )) -gt $_tuish_progress_blk_edge
	then _tuish_progress_blk_newrow
	fi
	_tuish_out '.'
	_tuish_progress_blk_rowdots=$(( _tuish_progress_blk_rowdots + 1 ))
	_tuish_progress_blk_col=$(( _tuish_progress_blk_col + 1 ))
	if test $_td_given -eq 1
	then
		_td_pad=$(( _tuish_progress_blk_edge - _tuish_progress_blk_col - _td_ann_w ))
		if test $_td_pad -lt 0; then _td_pad=0; fi
		_tuish_progress_spaces $_td_pad
		_tuish_progress_write "$_td_ann"
		_tuish_progress_blk_col=$(( _tuish_progress_blk_col + _td_pad + _td_ann_w ))
		_tuish_progress_blk_rowclosed=1
	fi
	return 0
}

# tuish_progress_block_finish [ANNOTATION]
# Idempotent.  Marks mode closes "]" (even on an early finish); the final
# ANNOTATION, if any, is wrapped in "[…]" and right-aligned to EDGE (a fresh
# row when the previous row was closed by an annotation).  TUISH_PROGRESS_COLS
# is the column the block stopped on, so the caller's tag lands in its column.
tuish_progress_block_finish ()
{
	local _tf_given=0 _tf_ann='' _tf_ann_w=0 _tf_pad
	if test $_tuish_progress_blk_done -eq 1; then return 0; fi
	_tuish_progress_blk_done=1
	if test $# -ge 1
	then
		_tf_given=1
		_tf_ann="[$1]"
		_tuish_progress_width "$_tf_ann"
		_tf_ann_w=$_tuish_pw
	fi
	if test "$_tuish_progress_blk_mode" = marks && test $_tuish_progress_blk_closed -eq 0
	then
		_tuish_progress_write ']'
		_tuish_progress_blk_closed=1
		_tuish_progress_blk_col=$(( _tuish_progress_blk_col + 1 ))
	fi
	if test $_tf_given -eq 1
	then
		if test "$_tuish_progress_blk_rowclosed" -eq 1
		then _tuish_progress_blk_newrow
		fi
		_tf_pad=$(( _tuish_progress_blk_edge - _tuish_progress_blk_col - _tf_ann_w ))
		if test $_tf_pad -lt 0; then _tf_pad=0; fi
		_tuish_progress_spaces $_tf_pad
		_tuish_progress_write "$_tf_ann"
		_tuish_progress_blk_col=$(( _tuish_progress_blk_col + _tf_pad + _tf_ann_w ))
	fi
	TUISH_PROGRESS_COLS=$_tuish_progress_blk_col
	return 0
}
