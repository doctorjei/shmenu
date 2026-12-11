#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# examples/form-demo.sh — the line-based form layer: a section, a question with
# a preamble and menu rows, then the prompt.
#
# Output only until the prompt: no raw mode, stty, or cursor movement. Feed an
# answer on stdin to run it non-interactively:
#
#   printf 'p\n' | sh examples/form-demo.sh

set -eu

#@bundle
_dir="$(cd "$(dirname "$0")" && pwd)"
_tuish_src_dir="${_dir}/../src"
. "$_tuish_src_dir/compat.sh"
tuish_need form
#@bundle-end

tuish_fnfix

tuish_section 'Network' intro
tuish_sub 'How should the box reach the network?'

tuish_question_begin 'Choose a mode' bph ': ' 1
tuish_question_preamble 'Bridge shares the host network; ports publishes only the selected ones.'
tuish_question_item b 'Bridge' 'share the host network'
tuish_question_item p 'Ports' 'publish selected ports'
tuish_question_item h 'Host-only' 'no external access'
tuish_question_ask

printf '\nchosen: %s (%s)\n' "$TUISH_QUESTION_LABEL" "$TUISH_PROMPT_CHOICE"
