# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Load guard: skip re-definition if already sourced (see tui.sh).
if test -n "${_tuish_prompt_loaded:-}"; then return 0; fi
_tuish_prompt_loaded=1

# Dependencies (auto-sourced): palette (semantic roles).
tuish_need palette

# src/prompt.sh — prompt layer: choice, yes/no, and free-text input.
# Source after compat.sh.  Do not execute directly.
#
# Entry points:
#   tuish_prompt      primitive (choice cluster, full argument list)
#   tuish_ask_choice  looped choice convenience
#   tuish_ask_yn      looped yes/no convenience (sets TUISH_PROMPT_BOOL)
#   tuish_ask_text    free-text input (default shown in brackets, no loop)
#   tuish_ask_path    path text input (same contract; uses file completion in capable backend)
#
# tuish_prompt PROMPT OPTIONS [SUFFIX=': '] [DEFAULT_ENTRY=0] [LOOPED=1] [INVALID_MSG]
#   PROMPT        — question text. Bare; does not end in '?', ':', or other suffix punctuation.
#   OPTIONS       — option characters in display order (e.g. "ync")
#   SUFFIX        — text after cluster (default ": "; yes/no prompts pass "? ").
#   DEFAULT_ENTRY — 0-based index into OPTIONS of the default (default 0; -1 = none)
#   LOOPED        — 1/true/yes/on (default) loop until valid; 0/false/no/off return after one read
#   INVALID_MSG   — printed to stderr on invalid input (default "Invalid choice"; empty = none)
#
# Indent is changed by setting  TUISH_PROMPT_INDENT (default two spaces; empty = none).
#
# Result (the distinct outcomes of a non-looping call):
#   TUISH_PROMPT_RESULT  = choice | quit | invalid | eof
#   TUISH_PROMPT_CHOICE  = chosen character (lowercase) for `choice` only.
#   rc                   = 0 for choice/quit; 1 for invalid/eof
#
# "quit" is matched *before* options; it wins if it overlaps an option. The quit value is settable
# via TUISH_PROMPT_QUIT (default "q quit"), a space-separated list of tokens (e.g., "q quit",
# "exit", …). Empty = disabled. Matched case-insensitively & shared by choice & text prompts.
#
# Rendering is as follows: "<INDENT><PROMPT> [<options>] {SUFFIX}". Examples, for INDENT="  ":
# 'tuish_prompt "Which option" "abc" ": " 1' => "  Which option [a/B/c]: "
# 'tuish_prompt "Proceed" "yn" "? " 0'       => "  Proceed [Y/n]? "
#
# The default option is capitalized and highlighted. If palette is off, this degrades to plain
# text. Input is a single line read (Enter-terminated). When LOOPED=0, invoke in a guard (not bare).

# The palette roles this prompt paints with are as follows:
#   text   — prompt body and suffix
#   muted  — brackets, separators ("/", & non-default options
#   accent — default option (capitalized and colored)

# Settable options
TUISH_PROMPT_QUIT='q quit' # Quit tokens (space-separated, case-insensitive). Empty = none

TUISH_PROMPT_INDENT='  ' # Leading prompt indent; set to '' to remove it.

# Completion hint for completion-capable backend:
#   'path' — filename completion (TAB)
#   ''     — no completion
#
# NOTE: Pure line backend cannot complete; it ignores this & reads the line.
TUISH_PROMPT_COMPLETE=''

tuish_prompt ()
{
	# ── params ───────────────────────────────────────────────────
	_tuish_prompt_text=$1
	_tuish_prompt_choices=$2
	_tuish_prompt_suffix=${3-': '}
	_tuish_prompt_defidx=${4:-0}
	_tuish_prompt_looped=${5:-1}
	_tuish_prompt_invalid=${6:-'Invalid choice'}
	case "$_tuish_prompt_looped" in
		0|false|no|off|none) _tuish_prompt_looped=0;;
		*) _tuish_prompt_looped=1;;
	esac

	# lowercase the quit tokens once
	_tuish_prompt_quit=$(printf '%s' "$TUISH_PROMPT_QUIT" | tr 'A-Z' 'a-z')

	# ── resolve the default character (or none) ──────────────────
	_tuish_prompt_defchar=''
	if test $_tuish_prompt_defidx -ge 0
	then
		_tuish_prompt_s=$_tuish_prompt_choices
		_tuish_prompt_i=$_tuish_prompt_defidx
		while test $_tuish_prompt_i -gt 0
		do
			_tuish_prompt_s=${_tuish_prompt_s#?}
			_tuish_prompt_i=$((_tuish_prompt_i - 1))
		done
		_tuish_prompt_defchar=${_tuish_prompt_s%"${_tuish_prompt_s#?}"}
	fi

	# ── prompt loop ──────────────────────────────────────────────
	while :
	do
		# paint "  PROMPT [X/y/z]: " (no newline)
		printf '%s' "$TUISH_PROMPT_INDENT"
		palette_code text
		printf '%s ' "$_tuish_prompt_text"
		palette_code muted
		printf '['
		_tuish_prompt_rest=$_tuish_prompt_choices
		_tuish_prompt_i=0
		while test -n "$_tuish_prompt_rest"
		do
			_tuish_prompt_c=${_tuish_prompt_rest%"${_tuish_prompt_rest#?}"}
			_tuish_prompt_rest=${_tuish_prompt_rest#?}
			if test $_tuish_prompt_i -gt 0
			then
				palette_code muted
				printf '/'
			fi
			if test $_tuish_prompt_i -eq $_tuish_prompt_defidx
			then
				_tuish_prompt_u=$(printf '%s' "$_tuish_prompt_c" | tr 'a-z' 'A-Z')
				palette_code accent
				printf '%s' "$_tuish_prompt_u"
			else
				palette_code muted
				printf '%s' "$_tuish_prompt_c"
			fi
			_tuish_prompt_i=$((_tuish_prompt_i + 1))
		done
		palette_code muted
		printf ']'
		palette_code text
		printf '%s' "$_tuish_prompt_suffix"
		palette_reset

		# read + normalize
		IFS= read -r _tuish_prompt_ans || { TUISH_PROMPT_RESULT=eof; TUISH_PROMPT_CHOICE=''; return 1; }
		_tuish_prompt_ans=${_tuish_prompt_ans#"${_tuish_prompt_ans%%[! ]*}"}
		_tuish_prompt_ans=${_tuish_prompt_ans%"${_tuish_prompt_ans##*[! ]}"}
		_tuish_prompt_ans=$(printf '%s' "$_tuish_prompt_ans" | tr 'A-Z' 'a-z')

		# 1. quit (before options, so it wins on overlap)
		if test -n "$_tuish_prompt_ans"
		then
			for _tuish_prompt_q in $_tuish_prompt_quit
			do
				if test "$_tuish_prompt_ans" = "$_tuish_prompt_q"
				then
					TUISH_PROMPT_RESULT=quit
					TUISH_PROMPT_CHOICE=''
					return 0
				fi
			done
		fi

		# 2. default on empty
		if test -z "$_tuish_prompt_ans"
		then
			if test -n "$_tuish_prompt_defchar"
			then
				TUISH_PROMPT_RESULT=choice
				TUISH_PROMPT_CHOICE=$_tuish_prompt_defchar
				return 0
			fi
		else
			# 3. valid single character
			if test "${#_tuish_prompt_ans}" -eq 1
			then
				case "$_tuish_prompt_choices" in
					*"$_tuish_prompt_ans"*)
						TUISH_PROMPT_RESULT=choice
						TUISH_PROMPT_CHOICE=$_tuish_prompt_ans
						return 0;;
				esac
			fi
		fi

		# invalid
		TUISH_PROMPT_CHOICE=''
		if test -n "$_tuish_prompt_invalid"
		then
			printf '%s\n' "$_tuish_prompt_invalid" >&2
		fi
		if test $_tuish_prompt_looped -eq 0
		then
			TUISH_PROMPT_RESULT=invalid
			return 1
		fi
	done
}

# ── convenience functions ───────────────────────────────────────────────────────────────────────
#
# Looped wrappers over tuish_prompt — same contract & results.
#
#   tuish_ask_choice PROMPT OPTIONS [DEFAULT_ENTRY=0]
#       → TUISH_PROMPT_RESULT / TUISH_PROMPT_CHOICE, as tuish_prompt.
#
#   tuish_ask_yn PROMPT [DEFAULT_ENTRY=0]
#       → as above, plus TUISH_PROMPT_BOOL = 1 (y) | 0 (n) when RESULT=choice;
#         empty on quit/eof. DEFAULT_ENTRY=0 shows capital Y as the default.
#
# ⚠ Wrappers loop; invalid input repaints prompt. 1 is returned only on EOF. Use guard if needed.

tuish_ask_choice ()
{
	tuish_prompt "$1" "$2" ': ' "${3:-0}" 1 'Invalid choice'
}

tuish_ask_yn ()
{
	TUISH_PROMPT_BOOL=''
	# yes/no closes with '? ' after the cluster.
	tuish_prompt "$1" 'yn' '? ' "${2:-0}" 1 'Please answer y or n' || return 1
	if test "$TUISH_PROMPT_RESULT" = choice
	then
		case "$TUISH_PROMPT_CHOICE" in
			y) TUISH_PROMPT_BOOL=1;;
			*) TUISH_PROMPT_BOOL=0;;
		esac
	fi
	return 0
}

# ── free-text input ──────────────────────────────────────────────────────────
#
# tuish_ask_text PROMPT [DEFAULT]
#   PROMPT  — bare label (no trailing ':' — the suffix supplies it)
#   DEFAULT — shown in brackets; empty/absent = no default & no brackets; printed as given:
#     "  <label> [<default>]: "     with a default
#     "  <label>: "                 with none
#
# Result:
#   TUISH_PROMPT_RESULT = text | quit | eof
#   TUISH_PROMPT_TEXT   = answer (DEFAULT substituted when answer is empty); '' on quit/eof.
#   rc: 0 for text/quit; 1 for eof.
#
# Answer is returned as typed (no trimming except for quit check), so leading/trailing spaces
# survive. Empty answer with NO default is valid empty result; caller decides whther to re-ask.
#
# ⚠ Non-looping. Returns 1 on EOF; compat.sh runs `set -e`, so guard calls when EOF matters.

tuish_ask_text ()
{
	_tuish_text_prompt=$1
	_tuish_text_def=${2-}
	_tuish_text_quit=$(printf '%s' "$TUISH_PROMPT_QUIT" | tr 'A-Z' 'a-z')

	# paint "  label [default]: " (no newline)
	printf '%s' "$TUISH_PROMPT_INDENT"
	palette_code text
	printf '%s' "$_tuish_text_prompt"
	if test -n "$_tuish_text_def"
	then
		printf ' '
		palette_code muted
		printf '['
		palette_code accent
		printf '%s' "$_tuish_text_def"
		palette_code muted
		printf ']'
	fi
	palette_code text
	printf ': '
	palette_reset

	IFS= read -r _tuish_text_ans || { TUISH_PROMPT_RESULT=eof; TUISH_PROMPT_TEXT=''; return 1; }

	# quit: whole answer, trimmed of spaces and case-folded (the value is not
	# trimmed — this trimmed copy is only for the comparison)
	_tuish_text_trim=${_tuish_text_ans#"${_tuish_text_ans%%[! ]*}"}
	_tuish_text_trim=${_tuish_text_trim%"${_tuish_text_trim##*[! ]}"}
	_tuish_text_trim=$(printf '%s' "$_tuish_text_trim" | tr 'A-Z' 'a-z')
	if test -n "$_tuish_text_trim"
	then
		for _tuish_text_q in $_tuish_text_quit
		do
			if test "$_tuish_text_trim" = "$_tuish_text_q"
			then
				TUISH_PROMPT_RESULT=quit
				TUISH_PROMPT_TEXT=''
				return 0
			fi
		done
	fi

	# empty answer takes default
	if test -z "$_tuish_text_ans" && test -n "$_tuish_text_def"
	then
		_tuish_text_ans=$_tuish_text_def
	fi
	TUISH_PROMPT_TEXT=$_tuish_text_ans
	TUISH_PROMPT_RESULT=text
	return 0
}

# ── path input ───────────────────────────────────────────────────────────────
#
# tuish_ask_path PROMPT [DEFAULT]
#
# Same rendering, handling, & result contract as tuish_ask_text. Variant exists so completion-
# capable backend knows this is filesystem path & should offer tab filename completion. It sets
# TUISH_PROMPT_COMPLETE='path' for duration of call & restores previous value afterwards. Current
# line backend ignores hint: it cannot complete & reads the line.
#
#  Path existence, creation, `~`/relative resolution, & "None" handling are app policy.

tuish_ask_path ()
{
	_tuish_path_prev=$TUISH_PROMPT_COMPLETE
	_tuish_path_rc=0
	TUISH_PROMPT_COMPLETE='path'
	tuish_ask_text "$1" "${2-}" || _tuish_path_rc=$?
	TUISH_PROMPT_COMPLETE=$_tuish_path_prev
	return $_tuish_path_rc
}
