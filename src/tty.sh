# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Load guard: skip re-definition if already sourced (see tui.sh).
if test -n "${_tuish_tty_loaded:-}"; then return 0; fi
_tuish_tty_loaded=1

# src/tty.sh — terminal-mode primitives for the full-screen stack
# (full tree only). Source after compat.sh. tui.sh's device layer and raw.sh's
# line-tier raw input load it through `tuish_need tty`; the line-based tree has
# no stty code at all, which is why these live here and not in compat.sh.
#
# Provides:
#   _tuish_tty_save/_raw/_restore  terminal-mode snapshot, raw enter, restore
#   _tuish_stty                    stty present (1/0), probed once
#   _tuish_read_n/_k/_s/_t         read-flag support (1/0), probed once

# The fnfix pass must leave the full-screen entry points alone. compat.sh owns
# the shared skip list; append ours before any fnfix call.
_tuish_fnfix_skip="$_tuish_fnfix_skip tuish_init _tuish_device_init _tuish_init_term tuish_fini tuish_run"

# ─── Terminal mode primitives ────────────────────────────────────
# Shared terminal-mode enter/restore for tui.sh's device layer and raw.sh's
# line-layer raw input. These do not trap signals or touch screen state; the
# caller owns that.
#
# _tuish_tty_save  — snapshot stty (-g) into _tuish_tty_saved. Callers copy it
#                    into their own state so two modules cannot clobber each
#                    other.
# _tuish_tty_raw   — enter raw mode: one stty call every build accepts, plus a
#                    best-effort `discard undef`. busybox validates the whole
#                    argument list before applying it, so a flag it lacks would
#                    abort the entire call and silently leave the terminal
#                    cooked.
# _tuish_tty_restore SNAPSHOT — restore SNAPSHOT; fall back to the last saved
#                    state, then `stty sane echo icanon`.

_tuish_tty_saved=''

_tuish_tty_save ()
{
	_tuish_tty_saved="$(stty -g 2>/dev/null)" || _tuish_tty_saved=''
}

_tuish_tty_raw ()
{
	stty raw -echo -ctlecho -isig -icanon -ixon -ixoff -tostop -ocrnl \
		-icrnl -inlcr -igncr \
		intr undef quit undef werase undef time 0 2>/dev/null || :
	stty discard undef 2>/dev/null || :
}

_tuish_tty_restore ()
{
	if test -n "${1:-}" && stty "$1" 2>/dev/null
	then return 0
	fi
	if test -n "$_tuish_tty_saved" && stty "$_tuish_tty_saved" 2>/dev/null
	then return 0
	fi
	stty sane echo icanon 2>/dev/null || :
	return 0
}

# ─── Probes ─────────────────────────────────────────────────────
# One-time capability checks for raw input. Same contract as compat.sh's:
# verify behavior, not recognition; cache the result and never re-probe.
_tuish_tty_probe ()
{
	if ( set +eu; eval "$2" ) 2>/dev/null
	then
		eval "$1=1"
	else
		eval "$1=0"
	fi
}

# stty presence in PATH. Gates raw-mode input; modules not using raw mode do
# not need it.
_tuish_tty_probe _tuish_stty 'command -v stty >/dev/null 2>&1'

# `read` flags. Recognition is insufficient, as flags vary independently: `-n`
# is bash/ksh93/mksh and `-k` is zsh, while `-s` and `-t` are nearly universal
# but not in every build.
_tuish_tty_probe _tuish_read_n 'printf "x\n" | { read -n 1 _tuish_probe_v; [ "$_tuish_probe_v" = x ]; }'
_tuish_tty_probe _tuish_read_k 'printf "x\n" | { read -k 1 -u 0 _tuish_probe_v; [ "$_tuish_probe_v" = x ]; }'
_tuish_tty_probe _tuish_read_s 'printf "x\n" | { read -s _tuish_probe_v; [ "$_tuish_probe_v" = x ]; }'
_tuish_tty_probe _tuish_read_t 'printf "x\n" | { read -t 1 _tuish_probe_v; [ "$_tuish_probe_v" = x ]; }'

# The harness is single-use; drop it so "no re-probing" is enforced by absence.
unset -f _tuish_tty_probe
