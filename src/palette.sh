# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Load guard: skip re-definition if already sourced (see compat.sh).
if test -n "${_tuish_palette_loaded:-}"; then return 0; fi
_tuish_palette_loaded=1

# src/palette.sh — a small, general, re-themable color surface.
#
# A thin, dependency-free, dash-clean layer over plain SGR. It exposes a modest set of generic
# semantic roles ("error", "success", ...) & collapses emitted elements when color is off; thus,
# callers can build strings without tracking on/off state.
#
# Roles are *general*, chosen from ordinary TUI needs, with sensible defaults. They can also be
# re-themed using `palette_set`. (See docs/palette.md for more information.)
#
# On/off is flag-based (deterministic), not tty/env-based:
# - PALETTE_ANSI env: read once at source time: unset or "1" = on, "0"/"false"/"off" = off
# - palette_on / palette_off : runtime override
# - NO_COLOR is *not* honored to keep default output byte-identical; it must be wired to use it:
#     `test -n "${NO_COLOR:-}" && palette_off`
#
# API:
#   palette_set ROLE SGR     -> override a role's SGR (e.g. `palette_set error 1;31`)
#   palette_code ROLE        -> print the SGR sequence (ESC[...m), or nothing when off
#   palette_reset            -> print the reset sequence (ESC[0m), or nothing when off
#   palette_wrap ROLE TEXT   -> print TEXT wrapped in ROLE + reset; TEXT verbatim when off
#
# The literal ESC byte carries no backslash or '%', so palette_code output can be passed
# directly to any output primitive.

# ─── on/off state ──────────────────────────────────────────────────
_palette_on=1
case "${PALETTE_ANSI:-}" in
	0|false|no|off) _palette_on=0;;
esac

palette_on  () { _palette_on=1; }
palette_off () { _palette_on=0; }

# palette_enabled — rc 0 when color is on. For a backend that must know whether
# emitting escapes at all is acceptable (the prompt's readline backend).
palette_enabled () { test "$_palette_on" -eq 1; }

# The literal ESC byte. Computed once; the emit helpers gate on _palette_on.
_palette_esc="$(printf '\033')"

# ─── re-theming ────────────────────────────────────────────────────
# Override role SGR at runtime via `palette_set` & store in per-role variable (_palette_ov_<role>)
palette_set ()  # ROLE SGR
{
        # Names are validated; dynamic lookup never feeds untrusted tokens to eval.
	case "$1" in ''|*[!a-zA-Z0-9_]*) return 1;; esac
	eval "_palette_ov_$1=\"\$2\""
	return 0
}

# ─── role table ────────────────────────────────────────────────────
# Sets _palette_sgr to SGR fragment ('' if unknown); runtime override beats default table.
_palette_role ()
{
        # To add a role, add one case arm here.
	case "$1" in ''|*[!a-zA-Z0-9_]*) _palette_sgr=''; return 0;; esac

	# runtime override
	eval "_palette_sgr=\"\${_palette_ov_$1:-}\""
	if test -n "$_palette_sgr"
	then return 0
	fi

	# defaults
	case "$1" in
		# outcome / status
		error)      _palette_sgr='1;31';;   # bold red
		warning)    _palette_sgr='1;33';;   # bold yellow
		success)    _palette_sgr='1;32';;   # bold green
		# reference / chrome
		info)       _palette_sgr='36';;     # cyan
		accent)     _palette_sgr='35';;     # magenta
		path)       _palette_sgr='34';;     # blue (a path / file / link)
		# input / value
		value)      _palette_sgr='1;36';;   # bold cyan (a value / answer / input)
		# text
		text)       _palette_sgr='0';;      # default foreground
		note)       _palette_sgr='3';;      # italic — explainers / follow-on notes
		muted)      _palette_sgr='2';;      # dim / de-emphasized
		strong)     _palette_sgr='1';;      # bold
		label)      _palette_sgr='97';;     # bright white (a field label)
		# structure
		heading)    _palette_sgr='1;4';;    # bold underline
		subtitle)   _palette_sgr='4';;      # underline
		title)      _palette_sgr='1;34';;   # bold blue
		*)          _palette_sgr='';;
	esac
}

# ─── emit helpers ──────────────────────────────────────────────────
palette_code ()
{
	test "$_palette_on" -eq 1 || return 0
	_palette_role "$1"
	test -n "$_palette_sgr" || return 0
	printf '%s' "${_palette_esc}[${_palette_sgr}m"
}

palette_reset ()
{
	test "$_palette_on" -eq 1 || return 0
	printf '%s' "${_palette_esc}[0m"
}

palette_wrap ()
{
	if test "$_palette_on" -eq 1
	then
		_palette_role "$1"
		if test -n "$_palette_sgr"
		then
			printf '%s%s%s' "${_palette_esc}[${_palette_sgr}m" "$2" "${_palette_esc}[0m"
			return 0
		fi
	fi
	printf '%s' "$2"
}
