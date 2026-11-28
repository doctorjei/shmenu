#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for line-based prompt layer: choice, yes/no, text, path. Rendering is checked with
# palette off, so expected strings are plain characters.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
. "$TESTS_DIR/lib/test_framework.sh"

PALETTE_ANSI=0
export PALETTE_ANSI

_tuish_src_dir="$TESTS_DIR/../src"
. "$_tuish_src_dir/compat.sh"
tuish_need prompt

_tmp="${TMPDIR:-/tmp}/shmenu-test-prompt.$$"
trap 'rm -f "$_tmp"' 0

printf 'Unit tests: prompt layer (choice / yn / text / path)\n'

# ── choice ───────────────────────────────────────────────────────
tuish_ask_choice 'Which' 'abc' 1 >"$_tmp" 2>&1 <<'EOF'
b
EOF
assert_eq "$TUISH_PROMPT_RESULT" choice 'choice: result'
assert_eq "$TUISH_PROMPT_CHOICE" b 'choice: chosen char'
assert_eq "$(cat "$_tmp")" '  Which [a/B/c]: ' 'choice: droste render'

tuish_ask_choice 'Which' 'abc' 0 >"$_tmp" 2>&1 <<'EOF'
x
c
EOF
assert_eq "$TUISH_PROMPT_CHOICE" c 'choice: invalid then valid'
assert_contains "$(cat "$_tmp")" 'Invalid choice' 'choice: invalid message'

tuish_ask_choice 'Which' 'abc' 0 >"$_tmp" 2>&1 <<'EOF'
q
EOF
assert_eq "$TUISH_PROMPT_RESULT" quit 'choice: q quits'

tuish_ask_choice 'Which' 'abc' 0 >"$_tmp" 2>&1 <<'EOF'
quit
EOF
assert_eq "$TUISH_PROMPT_RESULT" quit 'choice: quit quits'

# ── yes/no ───────────────────────────────────────────────────────
tuish_ask_yn 'Proceed' 0 >"$_tmp" 2>&1 <<'EOF'
n
EOF
assert_eq "$TUISH_PROMPT_BOOL" 0 'yn: n is 0'
assert_eq "$(cat "$_tmp")" '  Proceed [Y/n]? ' 'yn: droste render'

tuish_ask_yn 'Proceed' 0 >"$_tmp" 2>&1 <<'EOF'

EOF
assert_eq "$TUISH_PROMPT_BOOL" 1 'yn: empty takes default y'

tuish_ask_yn 'Proceed' 0 >"$_tmp" 2>&1 <<'EOF'
quit
EOF
assert_eq "$TUISH_PROMPT_RESULT" quit 'yn: quit'
assert_eq "$TUISH_PROMPT_BOOL" '' 'yn: quit leaves BOOL empty'

# ── text ─────────────────────────────────────────────────────────
tuish_ask_text 'Name' 'world' >"$_tmp" 2>&1 <<'EOF'
Claude
EOF
assert_eq "$TUISH_PROMPT_RESULT" text 'text: result'
assert_eq "$TUISH_PROMPT_TEXT" Claude 'text: value'
assert_eq "$(cat "$_tmp")" '  Name [world]: ' 'text: droste render'

tuish_ask_text 'Name' 'world' >"$_tmp" 2>&1 <<'EOF'

EOF
assert_eq "$TUISH_PROMPT_TEXT" world 'text: empty takes default'

tuish_ask_text 'Name' >"$_tmp" 2>&1 <<'EOF'

EOF
assert_eq "$TUISH_PROMPT_RESULT" text 'text: no default, empty is valid'
assert_eq "$TUISH_PROMPT_TEXT" '' 'text: no default, empty value'
assert_eq "$(cat "$_tmp")" '  Name: ' 'text: no brackets without default'

tuish_ask_text 'Name' >"$_tmp" 2>&1 <<'EOF'
  QuIt
EOF
assert_eq "$TUISH_PROMPT_RESULT" quit 'text: quit is trimmed + case-folded'
assert_eq "$TUISH_PROMPT_TEXT" '' 'text: quit leaves value empty'

# ── path ─────────────────────────────────────────────────────────
TUISH_PROMPT_COMPLETE='sentinel'
tuish_ask_path 'Config dir' '/etc/x' >"$_tmp" 2>&1 <<'EOF'

EOF
assert_eq "$TUISH_PROMPT_TEXT" '/etc/x' 'path: empty takes default'
assert_eq "$(cat "$_tmp")" '  Config dir [/etc/x]: ' 'path: droste render'
assert_eq "$TUISH_PROMPT_COMPLETE" sentinel 'path: completion hint restored'

tuish_ask_path 'Config dir' >"$_tmp" 2>&1 <<'EOF'
~/cfg
EOF
assert_eq "$TUISH_PROMPT_TEXT" '~/cfg' 'path: typed value'
assert_eq "$(cat "$_tmp")" '  Config dir: ' 'path: no brackets without default'

tuish_ask_path 'Config dir' >"$_tmp" 2>&1 <<'EOF'
q
EOF
assert_eq "$TUISH_PROMPT_RESULT" quit 'path: quit applies'

# ── indent is settable ───────────────────────────────────────────
TUISH_PROMPT_INDENT=''
tuish_ask_text 'Name' >"$_tmp" 2>&1 <<'EOF'

EOF
assert_eq "$(cat "$_tmp")" 'Name: ' 'text: indent can be removed'
TUISH_PROMPT_INDENT='  '

test_summary
