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
#   _tuish_tty_dd_timing           min 0/time 1 read timing for the dd tier
#   _tuish_stty                    stty can set raw mode on stdin (1/0)
#   _tuish_read_n/_k/_s/_t         read-flag support (1/0), probed once
#   _tuish_read_dd                 dd can read a chunk (1/0), probed once
#   _tuish_dd_byte                 buffered one-byte reader for the dd tier

# The fnfix pass must leave the full-screen entry points alone. compat.sh owns
# the shared skip list; append ours before any fnfix call. The list is matched
# with *" $name "* — every entry needs a space on BOTH sides, so the trailing
# space here is load-bearing: without it the last name (tuish_run) is converted
# to a ksh-style function, whose scope discards WINCH while it blocks in read.
_tuish_fnfix_skip="$_tuish_fnfix_skip tuish_init _tuish_device_init _tuish_init_term tuish_fini tuish_run "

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

# Read timing for the `dd` tier. VMIN=0/VTIME=1 makes each read return after at
# most 0.1 s; a key still returns immediately, and an empty read is an idle tick.
# Only the dd tier calls this; the read -n/-k tier keeps blocking semantics.
_tuish_tty_dd_timing ()
{
	stty min 0 time 1 2>/dev/null || :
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
# verify behavior, not recognition; cache the result and never re-probe. The
# container is a command substitution for the same fork-free reason (see
# compat.sh); stderr is redirected inside it so a failing probe is contained.
_tuish_tty_probe ()
{
	if _tuish_probe_r=$( set +eu; eval "$2" 2>/dev/null )
	then
		eval "$1=1"
	else
		eval "$1=0"
	fi
}

# stty must be able to set raw mode on the CURRENT stdin, not merely exist in
# PATH: a fork-free host (wasi-sh) ships the applet but rejects the ioctl
# ("cannot perform all requested operations"). Save the terminal state, switch
# to raw, and restore it; a restore failure falls back to `stty sane` so the
# probe cannot leave the caller's terminal raw.
_tuish_tty_probe _tuish_stty '
	_tuish_probe_state=$(stty -g 2>/dev/null) || exit 1
	stty raw 2>/dev/null || exit 1
	if stty "$_tuish_probe_state" 2>/dev/null
	then :
	else stty sane 2>/dev/null || :
	     exit 1
	fi
'

# `read` flags. Recognition is insufficient, as flags vary independently: `-n`
# is bash/ksh93/mksh and `-k` is zsh, while `-s` and `-t` are nearly universal
# but not in every build.
_tuish_tty_probe _tuish_read_n 'printf "x\n" | { read -n 1 _tuish_probe_v; [ "$_tuish_probe_v" = x ]; }'
_tuish_tty_probe _tuish_read_k 'printf "x\n" | { read -k 1 -u 0 _tuish_probe_v; [ "$_tuish_probe_v" = x ]; }'
_tuish_tty_probe _tuish_read_s 'printf "x\n" | { read -s _tuish_probe_v; [ "$_tuish_probe_v" = x ]; }'
_tuish_tty_probe _tuish_read_t 'printf "x\n" | { read -t 1 _tuish_probe_v; [ "$_tuish_probe_v" = x ]; }'

# `dd` can read one byte (the last-resort single-key backend: stty works but
# the shell has no read -n/-k, as on dash). Not part of the minimal core — it
# is probed and used only when present; absence falls back to line input.
_tuish_tty_probe _tuish_read_dd '
	_tuish_probe_v=$(printf x | dd bs=1 count=1 2>/dev/null; printf X)
	[ "${_tuish_probe_v%X}" = x ]
'

# The harness is single-use; drop it so "no re-probing" is enforced by absence.
unset -f _tuish_tty_probe
unset _tuish_probe_r 2>/dev/null || :

# ─── Buffered dd reader (dash tier) ──────────────────────────────
# One `dd` fills up to 64 bytes; the trailing sentinel keeps newlines that a
# command substitution would strip. Bytes are popped one at a time under the
# byte guard (LC_ALL=C), so `${?}` removes exactly one BYTE. NUL (Ctrl-Space)
# cannot live in a shell variable; that is the documented gap of this tier.
_tuish_dd_buf=''

_tuish_dd_fill ()
{
	_tuish_guard_enter
	_tuish_dd_buf=$(dd bs=64 count=1 2>/dev/null; printf X) || :
	_tuish_dd_buf=${_tuish_dd_buf%X}
	_tuish_guard_leave
}

# Read one byte into `_tuish_byte`. rc 1 on an empty read (idle timeout/EOF).
_tuish_dd_byte ()
{
	_tuish_guard_enter
	if test -z "$_tuish_dd_buf"; then _tuish_dd_fill; fi
	if test -z "$_tuish_dd_buf"
	then
		_tuish_guard_leave
		return 1
	fi
	_tuish_byte=${_tuish_dd_buf%"${_tuish_dd_buf#?}"}
	_tuish_dd_buf=${_tuish_dd_buf#?}
	_tuish_guard_leave
	return 0
}
