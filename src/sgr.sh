# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# src/sgr.sh — SGR (color + style) primitives, extracted from term.sh.
# Source after compat.sh and ord.sh. For the screen stack, source after tui.sh:
# the output sink is chosen once, at source time.
#
# Low-level ANSI SGR writers from term.sh, decoupled from full-screen `_tuish_write` / buffering
# machinery, written through compat.sh's `_tuish_out` (printf), or through tui.sh's
# `_tuish_write` when it is already sourced. Module needs no init nor stty.
#
# Provides:
#   tuish_bold/dim/italic/underline/blink/reverse/strikethrough
#   tuish_sgr CODE                             - emit an SGR sequence (e.g. tuish_sgr '1;31')
#   tuish_sgr_reset                            - emit reset (SGR 0)
#   tuish_fg VAL                               - foreground color
#   tuish_bg VAL                               - background color
#   tuish_style [bold] [dim] ... [fg=N] [bg=N] - one combined reset+sequence
#   tuish_fg_seq/bg_seq/sgr_seq/sgr_reset_seq/style_seq - build into TUISH_SEQ
#
# VAL for tuish_fg/bg: 0-7 basic, 8-15 bright, 16-255 256-palette, R:G:B truecolor, or 'default'
# (to reset a role). Unified grammar (_tuish_color_params) shared by tuish_fg/bg and tuish_style.
#
# Semantic role layer (lib/palette.sh: error/success/...) sits sits on top of these.
#
# Load guard: skip re-definition if already sourced.
if test -n "${_tuish_sgr_loaded:-}"; then return 0; fi
_tuish_sgr_loaded=1

# Dependencies (auto-sourced): ord (the cached ESC byte and code tables).
tuish_need ord

if command -v _tuish_write >/dev/null 2>&1
then _tuish_sgr_out=_tuish_write
else _tuish_sgr_out=_tuish_out
fi

tuish_sgr ()            { "$_tuish_sgr_out" "\033[${1}m"; }
tuish_sgr_reset ()      { "$_tuish_sgr_out" '\033[0m'; }

# Text attributes
tuish_bold ()           { "$_tuish_sgr_out" '\033[1m'; }
tuish_dim ()            { "$_tuish_sgr_out" '\033[2m'; }
tuish_italic ()         { "$_tuish_sgr_out" '\033[3m'; }
tuish_underline ()      { "$_tuish_sgr_out" '\033[4m'; }
tuish_blink ()          { "$_tuish_sgr_out" '\033[5m'; }
tuish_reverse ()        { "$_tuish_sgr_out" '\033[7m'; }
tuish_strikethrough ()  { "$_tuish_sgr_out" '\033[9m'; }

# ─── Color grammar ──────────────────────────────────────────────
# Sets _tuish_cparams to SGR param fragment (no leading ';' or 'm'). ROLE is fg or bg.
_tuish_color_params ()
{
	case "$2" in
		'')
			_tuish_cparams='';;
		default)
			if test "$1" = fg; then _tuish_cparams=39; else _tuish_cparams=49; fi;;
		*:*:*)
			# R:G:B truecolor → 38;2;R;G;B (fg) / 48;2;R;G;B (bg)
			_tuish_cp_t="${2#*:}"
			if test "$1" = fg
			then _tuish_cparams="38;2;${2%%:*};${_tuish_cp_t%%:*};${_tuish_cp_t#*:}"
			else _tuish_cparams="48;2;${2%%:*};${_tuish_cp_t%%:*};${_tuish_cp_t#*:}"
			fi;;
		*)
			if test "$1" = fg
			then
				if test "$2" -lt 8;    then _tuish_cparams="3$2"
				elif test "$2" -lt 16; then _tuish_cparams="9$(($2 - 8))"
				else _tuish_cparams="38;5;$2"
				fi
			else
				if test "$2" -lt 8;    then _tuish_cparams="4$2"
				elif test "$2" -lt 16; then _tuish_cparams="10$(($2 - 8))"
				else _tuish_cparams="48;5;$2"
				fi
			fi;;
	esac
}
tuish_fg ()             { _tuish_color_params fg "$1"; "$_tuish_sgr_out" "\033[${_tuish_cparams}m"; }
tuish_bg ()             { _tuish_color_params bg "$1"; "$_tuish_sgr_out" "\033[${_tuish_cparams}m"; }

# A 'tuish_style [bold] [dim] [italic] [underline] [reverse] [strikethrough] [fg=N] [bg=N]' call
# emits a single SGR reset + combined sequence. Delegates to tuish_style_seq so the
# attribute grammar lives in one place.
tuish_style ()
{
	tuish_style_seq "$@"
	"$_tuish_sgr_out" "$TUISH_SEQ"
}

# ─── Sequence builders (batched, one-write rendering) ────────────
# These build an SGR escape INTO the variable TUISH_SEQ instead of writing it.
# A caller can then assemble a whole row (or segment) as ONE string —
# `row="${row}${TUISH_SEQ}${glyph}"` — and emit it with a single tuish_print,
# spending a *_seq call only when the colour/style CHANGES rather than one
# tuish_fg/tuish_sgr call per cell. On the shell-WASM target (and any slow
# interpreter) the per-frame function-call count is the dominant render cost,
# so this is 3-4x faster for dense output than the per-cell writers.
#
# CRUCIAL: the sequence is built from the LITERAL ESC byte (_tuish_chr_27,
# populated at ord.sh source time), NOT the string '\033'. A raw-ESC sequence
# contains no backslash and no '%', so it survives BOTH tuish_print's
# backslash/percent doubling (see tuish_print) AND _tuish_out's printf/echo
# verbatim — which is what lets it be embedded inside a row string that also
# carries arbitrary %/backslash-bearing text (e.g. an editor line). Building it
# with '\033' would get double-escaped and render literally. Same rationale as
# tuish_save_cursor's raw-ESC use (tui.sh). Colour grammar stays single-sourced
# in _tuish_color_params; the hot per-cell writers (tuish_fg/tuish_sgr/...)
# keep their direct one-call bodies.
TUISH_SEQ=''
tuish_fg_seq ()         { _tuish_color_params fg "$1"; TUISH_SEQ="${_tuish_chr_27}[${_tuish_cparams}m"; }
tuish_bg_seq ()         { _tuish_color_params bg "$1"; TUISH_SEQ="${_tuish_chr_27}[${_tuish_cparams}m"; }
tuish_sgr_seq ()        { TUISH_SEQ="${_tuish_chr_27}[${1}m"; }
tuish_sgr_reset_seq ()  { TUISH_SEQ="${_tuish_chr_27}[0m"; }
tuish_style_seq ()
{
	_tuish_seq_body='0'
	_tuish_seq_fg='' _tuish_seq_bg=''
	while test $# -gt 0
	do
		case "$1" in
			bold)          _tuish_seq_body="${_tuish_seq_body};1";;
			dim)           _tuish_seq_body="${_tuish_seq_body};2";;
			italic)        _tuish_seq_body="${_tuish_seq_body};3";;
			underline)     _tuish_seq_body="${_tuish_seq_body};4";;
			blink)         _tuish_seq_body="${_tuish_seq_body};5";;
			reverse)       _tuish_seq_body="${_tuish_seq_body};7";;
			strikethrough) _tuish_seq_body="${_tuish_seq_body};9";;
			fg=*)          _tuish_seq_fg="${1#*=}";;
			bg=*)          _tuish_seq_bg="${1#*=}";;
		esac
		shift
	done
	if test -n "$_tuish_seq_fg"
	then _tuish_color_params fg "$_tuish_seq_fg"; _tuish_seq_body="${_tuish_seq_body};${_tuish_cparams}"
	fi
	if test -n "$_tuish_seq_bg"
	then _tuish_color_params bg "$_tuish_seq_bg"; _tuish_seq_body="${_tuish_seq_body};${_tuish_cparams}"
	fi
	TUISH_SEQ="${_tuish_chr_27}[${_tuish_seq_body}m"
}
