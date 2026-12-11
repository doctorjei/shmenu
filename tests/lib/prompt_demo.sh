#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# prompt_demo.sh — drive the prompt layer from a pty for the readline
# integration test. Three prompts in a row; each answer, and the backend that
# produced it, is printed on stdout. Readline prompts go to stderr, so both
# streams are visible in a pane.
#
# Environment:
#   PROMPT_DEMO_MODE=off   palette_off, so the auto backend must stay line
#   PROMPT_DEMO_BACKEND    forwarded to TUISH_PROMPT_BACKEND (auto|line|readline)

_tuish_src_dir=$(cd "$(dirname "$0")/../../src" && pwd)
. "$_tuish_src_dir/compat.sh"
tuish_need prompt
tuish_fnfix

TUISH_PROMPT_QUIT=''

case "${PROMPT_DEMO_MODE:-auto}" in
	off) palette_off ;;
esac
TUISH_PROMPT_BACKEND=${PROMPT_DEMO_BACKEND:-auto}

printf 'READY\n'
tuish_ask_text 'Edit this' ''
printf 'TEXT=[%s] BACKEND=%s\n' "$TUISH_PROMPT_TEXT" "$TUISH_PROMPT_BACKEND_USED"
tuish_ask_choice 'Pick one' 'yn' 1
printf 'CHOICE=[%s] BACKEND=%s\n' "$TUISH_PROMPT_CHOICE" "$TUISH_PROMPT_BACKEND_USED"
tuish_ask_path 'Path' ''
printf 'PATH=[%s] BACKEND=%s\n' "$TUISH_PROMPT_TEXT" "$TUISH_PROMPT_BACKEND_USED"
printf 'DONE\n'
# Hold the pane open so the test can read DONE before tmux reaps it.
IFS= read -r _hold || :
