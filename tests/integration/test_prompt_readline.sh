#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# test_prompt_readline.sh — the prompt layer's readline backend on a real pty.
#
# One private tmux session runs tests/lib/prompt_demo.sh under the shell being
# tested; keys are sent and the pane is captured. The demo prints each answer
# and TUISH_PROMPT_BACKEND_USED, so the assertions cover both behavior and the
# backend choice:
#
#   bash, palette on, tty   → readline: arrows edit, TAB fills the default
#                             (without committing), TAB completes a path
#   bash, palette off, tty  → line: no escapes allowed, so no readline
#   other shells            → line: the probe has no readline to offer
#
# Line-backend runs type the same answers without editing keys.

set -eu

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
. "$TESTS_DIR/lib/test_framework.sh"
. "$TESTS_DIR/lib/tmux_helpers.sh"

TUISH_SCRIPT="$TESTS_DIR/lib/prompt_demo.sh"

WORK="${TMPDIR:-/tmp}/shmenu-prompt-pty.$$"
mkdir -p "$WORK"
: > "$WORK/unique-file"
cleanup () {
	cleanup_session
	rm -rf "$WORK"
	command tmux -L "$TUISH_TMUX_SOCK" kill-server 2>/dev/null || :
}
trap cleanup 0

IS_BASH=0
case "$TUISH_SHELL" in bash) IS_BASH=1 ;; esac

start_session () {   # mode backend
	cleanup_session
	tmux new-session -d -s "$TUISH_SESSION" -x 100 -y 30 -c "$WORK" \
		"env PROMPT_DEMO_MODE=$1 PROMPT_DEMO_BACKEND=$2 $TUISH_SHELL $TUISH_SCRIPT" \
		2>/dev/null
	_i=0
	_ready=0
	while test $_i -lt 100
	do
		if capture_pane | grep -q 'READY'
		then _ready=1; break; fi
		sleep 0.1
		_i=$((_i + 1))
	done
	assert_eq "$_ready" 1 "start: READY ($1/$2)"
}

check_contains () {   # expected label
	if wait_for_output "$1" 10
	then _r=ok
	else _r=missing; capture_pane | sed 's/^/    | /'
	fi
	assert_eq "$_r" ok "$2"
}

if test "$IS_BASH" -eq 1
then
	# ── bash, palette on: readline ───────────────────────────────
	start_session auto auto
	# "ac", Left, "b", Enter — a line editor changes the answer.
	send_hex 61 63 1b 5b 44 62 0d
	check_contains 'TEXT=[abc] BACKEND=readline' 'readline: arrows edit the line'

	# TAB fills the DEFAULT letter without committing it: the line shows "nx",
	# then Ctrl-U clears it and Enter takes the default.
	send_hex 09 78
	check_contains 'Pick one [y/N]: nx' 'readline: TAB inserts the default'
	send_hex 15 0d
	check_contains 'CHOICE=[n] BACKEND=readline' 'readline: empty line takes the default'

	# TAB at a path prompt is readline filename completion. A unique match is
	# completed with a trailing space (readline's own habit); Backspace removes
	# it so the answer is the filename itself.
	tmux send-keys -t "$TUISH_SESSION" 'uniq'
	tmux send-keys -t "$TUISH_SESSION" Tab
	check_contains 'Path: unique-file' 'readline: TAB completes a path'
	send_hex 7f 0d
	check_contains 'PATH=[unique-file] BACKEND=readline' 'readline: completed path is the answer'
	check_contains 'DONE' 'readline: demo finished'

	# ── bash, palette off: the escape contract wins ──────────────
	start_session off auto
	send_hex 61 62 63 0d
	check_contains 'TEXT=[abc] BACKEND=line' 'palette off: line backend on a tty'
	send_hex 0d
	check_contains 'CHOICE=[n] BACKEND=line' 'palette off: choice default'
	tmux send-keys -t "$TUISH_SESSION" 'unique-file'
	send_hex 0d
	check_contains 'PATH=[unique-file] BACKEND=line' 'palette off: path answer'
else
	# ── other shells: the line backend, on a tty ─────────────────
	start_session auto auto
	send_hex 61 62 63 0d
	check_contains 'TEXT=[abc] BACKEND=line' 'line: typed answer'
	send_hex 6e 0d
	check_contains 'CHOICE=[n] BACKEND=line' 'line: choice'
	tmux send-keys -t "$TUISH_SESSION" 'unique-file'
	send_hex 0d
	check_contains 'PATH=[unique-file] BACKEND=line' 'line: path answer'
fi

test_summary
