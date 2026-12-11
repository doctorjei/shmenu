# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Load guard: skip re-definition if already sourced (see tui.sh).
if test -n "${_tuish_raw_loaded:-}"; then return 0; fi
_tuish_raw_loaded=1

# Dependencies (auto-sourced): tty (terminal mode primitives and probes).
tuish_need tty

# src/raw.sh — raw input, a soft requirement.
# Source after compat.sh.  Do not execute directly.
#
# Terminal-mode setup uses tty.sh's shared _tuish_tty_save/_raw/_restore
# primitives, the same ones tui.sh's device layer uses.
#
# Sourcing this file OPTS IN to raw input. It is not pulled incidentally by
# modules that merely could use it; a module whose own functionality is raw
# input declares `tuish_need raw` at its top.
#
# Raw input degrades gracefully; its use requires acceptance of graceful functional downgrade.
# Tier is decided once (here) at source time from tty.sh's cached probes with no re-probing:
#
#   full   — stty & a single-key reader; signal capture & no echo
#   single — no stty, but a single-key `read`: always echos, signals are uncaptured
#   line   — no single-key reader: canonical line input with warning
#
# The single-key reader is `read -n 1`, `read -k 1`, or — on dash, which has
# stty but neither read flag — a buffered `dd` chunk reader (slow: ~4 ms/key,
# 0.1 s idle granularity). `dd` is outside the minimal core: when it is absent
# (klibc, wasi-sh) the tier is `line`, exactly as before.
#
# Public API:
#   tuish_raw_enter  — enter raw mode (no-op unless `full`)
#   tuish_raw_leave  — restore terminal (no-op unless `full`)
#   tuish_read_byte  — read one input unit into `_tuish_byte`. rc 0 on success, 1 on EOF/no input;
#                      in `full`/`single` this is one key; in `line` it is enter-terminated line.
#
# Signal-trap coordination (WINCH resize, INT/TERM/HUP exit, re-applying raw mode after SIGCONT)
# belongs to tinit/event-loop layer (if applicable), not here.

# ─── Tier selection (source time) ────────────────────────────────
_tuish_raw_backend=''
if test "${_tuish_read_n:-0}" -eq 1
then _tuish_raw_backend=read_n
elif test "${_tuish_read_k:-0}" -eq 1
then _tuish_raw_backend=read_k
elif test "${_tuish_read_dd:-0}" -eq 1 && test "${_tuish_stty:-0}" -eq 1
then _tuish_raw_backend=dd
fi

if test -z "$_tuish_raw_backend"
then
	# No single-character read; canonical line input only. Warn once to stderr.
	_tuish_raw_mode=line
	printf '%s\n' 'tuish: raw input unavailable (no single-character read); using line input' >&2
elif test "${_tuish_stty:-0}" -eq 1
then
	# stty & a single-key reader → true raw mode.
	_tuish_raw_mode=full
else
	# single-character read without stty → degraded single key.
	_tuish_raw_mode=single
fi

# ─── State ───────────────────────────────────────────────────────
_tuish_raw_active=0
_tuish_raw_saved=''

# ─── Enter / leave raw mode ──────────────────────────────────────

# Enter raw mode. No-op unless _tuish_raw_mode=full; idempotent.
tuish_raw_enter ()
{
	if test "$_tuish_raw_mode" != full
	then
		return 0
	fi
	if test "$_tuish_raw_active" -eq 1
	then
		return 0
	fi

	# Snapshot and raw flags live in compat.sh, shared with tui.sh's device layer.
	_tuish_tty_save
	_tuish_raw_saved=$_tuish_tty_saved
	_tuish_tty_raw
	# The dd tier reads chunks with a short timeout; keys still return at once.
	if test "$_tuish_raw_backend" = dd
	then _tuish_tty_dd_timing; fi

	_tuish_raw_active=1
	return 0
}

# Restore terminal. No-op unless _tuish_raw_mode=full and active.
tuish_raw_leave ()
{
	if test "$_tuish_raw_mode" != full
	then
		return 0
	fi
	if test "$_tuish_raw_active" -eq 0
	then
		return 0
	fi

	_tuish_tty_restore "$_tuish_raw_saved"

	_tuish_raw_active=0
	_tuish_raw_saved=''
	return 0
}

# ─── Read one input unit ─────────────────────────────────────────

# Read into `_tuish_byte`; rc 0 on success, 1 on EOF/no input. Call tuish_raw_enter first
# (required in `full` mode, no-op otherwise).
tuish_read_byte ()
{
	# `read -n1` counts CHARACTERS under a UTF-8 locale: one keystroke of a
	# multibyte character would arrive whole and break the byte-oriented event
	# parser. Pin C for the read, then restore the host's locale.
	_tuish_guard_enter
	_tuish_byte=''
	case "$_tuish_raw_mode" in
		full|single)
			# Exactly one key. In `full` mode stty raw is active, so this is single
			# keystroke; in `single` mode echo/signals stay on.
			if test "$_tuish_raw_backend" = dd
			then
				_tuish_dd_byte || { _tuish_guard_leave; return 1; }
			elif test "${_tuish_read_n:-0}" -eq 1
			then
				IFS= read -r -n 1 _tuish_byte 2>/dev/null || { _tuish_guard_leave; return 1; }
			else
				IFS= read -r -k 1 -u 0 _tuish_byte 2>/dev/null || { _tuish_guard_leave; return 1; }
			fi
			;;
		line)
			# Canonical input: a whole line, Enter-terminated.
			IFS= read -r _tuish_byte || { _tuish_guard_leave; return 1; }
			;;
	esac
	_tuish_guard_leave
	return 0
}
