#!/bin/sh

# SPDX-FileCopyrightText: 2026 Alexandre Gomes Gaigalas <alganet@gmail.com>
#
# SPDX-License-Identifier: ISC

# tmux session helpers for shmenu integration tests

TUISH_SHELL="${TUISH_SHELL:-bash}"
TUISH_SESSION="tuish_test_$$"

# Run against a private tmux server. A server shared with the operator's own
# session clamps new sessions to the attached client's size, so every capture
# missed the expected geometry. A private socket starts fresh and the -x/-y
# sizes are real; it also keeps tests out of the operator's session.
TUISH_TMUX_SOCK="${TUISH_TMUX_SOCK:-tuish-test-$$}"
tmux () { command tmux -L "$TUISH_TMUX_SOCK" "$@"; }

send_hex () {
	tmux send-keys -t "$TUISH_SESSION" -H $@ 2>/dev/null
}

capture_pane () {
	tmux capture-pane -t "$TUISH_SESSION" -p 2>/dev/null
}

wait_for_output () {
	local pattern="$1"
	local timeout="${2:-5}"
	local elapsed=0
	while test $elapsed -lt $((timeout * 10))
	do
		if capture_pane | grep -qF "$pattern"
		then
			return 0
		fi
		sleep 0.1
		elapsed=$((elapsed + 1))
	done
	return 1
}

cleanup_session () {
	tmux kill-session -t "$TUISH_SESSION" 2>/dev/null || :
}
