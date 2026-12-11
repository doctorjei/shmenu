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
tuish_fnfix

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

# ── labeled / prose cluster (ask_ync) ────────────────────────────
tuish_ask_ync 'Start servers' 1 >"$_tmp" 2>&1 <<'EOF'
c
EOF
assert_eq "$TUISH_PROMPT_RESULT" choice 'ync: result'
assert_eq "$TUISH_PROMPT_CHOICE" c 'ync: letter'
assert_eq "$(cat "$_tmp")" '  Start servers: [y]es, [N]o, or [c]ase-by-case? ' \
	'ync: droste render, default capitalised'

tuish_ask_ync 'Start' 0 >"$_tmp" 2>&1 <<'EOF'
yes
EOF
assert_eq "$TUISH_PROMPT_CHOICE" y 'ync: whole word accepted'

tuish_ask_ync 'Start' 0 >"$_tmp" 2>&1 <<'EOF'
no
EOF
assert_eq "$TUISH_PROMPT_CHOICE" n 'ync: whole word no'

# droste accepts the label alone ("case"); the layer accepts any prefix of the
# displayed word, so that and the full word both land.
tuish_ask_ync 'Start' 0 >"$_tmp" 2>&1 <<'EOF'
case
EOF
assert_eq "$TUISH_PROMPT_CHOICE" c 'ync: label prefix accepted'

tuish_ask_ync 'Start' 0 >"$_tmp" 2>&1 <<'EOF'
CASE-BY-CASE
EOF
assert_eq "$TUISH_PROMPT_CHOICE" c 'ync: full word, case-insensitive'

tuish_ask_ync 'Start' 1 >"$_tmp" 2>&1 <<'EOF'

EOF
assert_eq "$TUISH_PROMPT_CHOICE" n 'ync: empty takes the default (index 1)'

tuish_ask_ync 'Start' 0 >"$_tmp" 2>&1 <<'EOF'
zzz
c
EOF
assert_eq "$TUISH_PROMPT_CHOICE" c 'ync: invalid then valid'
assert_contains "$(cat "$_tmp")" 'Please answer y, n or c' 'ync: invalid message'

tuish_ask_ync 'Start' 0 >"$_tmp" 2>&1 <<'EOF'
quit
EOF
assert_eq "$TUISH_PROMPT_RESULT" quit 'ync: quit wins'

# The grammar is general: any KEY:LABEL spec renders the same way.
tuish_prompt 'Pick' 'a:lpha b:eta' ': ' 1 1 'Invalid' >"$_tmp" 2>&1 <<'EOF'
b
EOF
assert_eq "$TUISH_PROMPT_CHOICE" b 'labeled: custom spec, key'
assert_eq "$(cat "$_tmp")" '  Pick [a]lpha, or [B]eta: ' 'labeled: custom spec render'

tuish_prompt 'Pick' 'a:lpha b:eta' ': ' 0 1 'Invalid' >"$_tmp" 2>&1 <<'EOF'
a
EOF
assert_eq "$TUISH_PROMPT_CHOICE" a 'labeled: custom spec first key'

# A malformed token (key not one character) is refused, not rendered.
if _err=$(tuish_prompt 'Pick' 'yy:es' 2>&1 >"$_tmp"); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'labeled: malformed spec refused'
assert_contains "$_err" 'malformed OPTIONS' 'labeled: malformed spec message'

# ── raw answer + piped-input echo ────────────────────────────────
tuish_ask_text 'Name' 'world' >"$_tmp" 2>&1 <<'EOF'

EOF
assert_eq "$TUISH_PROMPT_ANSWER" '' 'answer: raw line, not the default'
assert_eq "$TUISH_PROMPT_TEXT" world 'answer: default still substituted'

tuish_ask_text 'Name' 'world' >"$_tmp" 2>&1 <<'EOF'
  spaced
EOF
assert_eq "$TUISH_PROMPT_ANSWER" '  spaced' 'answer: untrimmed, as typed'

TUISH_PROMPT_ECHO=1
tuish_ask_text 'Name' 'world' >"$_tmp" 2>&1 <<'EOF'
Claude
EOF
assert_eq "$(cat "$_tmp")" '  Name [world]: Claude' 'echo: answer appears in the transcript'

tuish_ask_yn 'Go' 0 >"$_tmp" 2>&1 <<'EOF'
x
n
EOF
assert_eq "$TUISH_PROMPT_BOOL" 0 'echo: yn invalid then valid'
assert_eq "$(cat "$_tmp")" '  Go [Y/n]? x
Please answer y or n
  Go [Y/n]? n' 'echo: every line read is echoed, invalid included'

# An explicitly empty INVALID_MSG re-prompts in silence (the doc's contract;
# '-' in the default is what makes "" different from "absent").
tuish_prompt 'Which' 'abc' ': ' 0 1 '' >"$_tmp" 2>&1 <<'EOF'
x
a
EOF
assert_eq "$TUISH_PROMPT_CHOICE" a 'choice: silent re-prompt goes on to a valid answer'
assert_eq "$(cat "$_tmp")" '  Which [A/b/c]: x
  Which [A/b/c]: a' 'choice: empty INVALID_MSG prints nothing'
TUISH_PROMPT_ECHO=''

# ── backend selection, fencing, palette gate ─────────────────────
assert_eq "$TUISH_PROMPT_BACKEND_USED" line 'backend: line is the default off a tty'

TUISH_PROMPT_BACKEND=readline
tuish_ask_text 'Name' >"$_tmp" 2>&1 <<'EOF'

EOF
assert_eq "$TUISH_PROMPT_BACKEND_USED" line 'backend: forced readline falls back off a tty'

TUISH_PROMPT_BACKEND=line
tuish_ask_text 'Name' >"$_tmp" 2>&1 <<'EOF'

EOF
assert_eq "$TUISH_PROMPT_BACKEND_USED" line 'backend: forced line'
TUISH_PROMPT_BACKEND=auto

# SGR fencing: every ESC[...m is wrapped in \001..\002 so readline does not
# count its bytes as columns.
esc=$(printf '\033') so=$(printf '\001') si=$(printf '\002')
_tuish_prompt_fence "${esc}[0;37mHi ${esc}[1;92mX"
assert_eq "$TUISH_PROMPT_FENCED" \
	"${so}${esc}[0;37m${si}Hi ${so}${esc}[1;92m${si}X" \
	'fence: SGR sequences are bracketed as non-printing'
_tuish_prompt_fence 'plain'
assert_eq "$TUISH_PROMPT_FENCED" plain 'fence: no SGR, unchanged'

# palette_enabled is the auto backend's "are escapes acceptable" gate.
palette_on
if palette_enabled; then _pe=on; else _pe=off; fi
assert_eq "$_pe" on 'palette: enabled predicate on'
palette_off
if palette_enabled; then _pe=on; else _pe=off; fi
assert_eq "$_pe" off 'palette: enabled predicate off'

# ── indent is settable ───────────────────────────────────────────
TUISH_PROMPT_INDENT=''
tuish_ask_text 'Name' >"$_tmp" 2>&1 <<'EOF'

EOF
assert_eq "$(cat "$_tmp")" 'Name: ' 'text: indent can be removed'
TUISH_PROMPT_INDENT='  '

# ── element roles (palette on) ───────────────────────────────────
palette_on
tuish_prompt 'Pick' 'abc' ': ' 1 0 >"$_tmp" 2>&1 <<'EOF'
b
EOF
_got=$(cat "$_tmp")
assert_contains "$_got" "${esc}[0;2m[" 'roles: bracket is muted'
assert_contains "$_got" "${esc}[0;35mB" 'roles: default is accent'
assert_contains "$_got" "${esc}[0;2mc" 'roles: option is muted'
assert_contains "$_got" "${esc}[0;39m/" 'roles: separator is body text'

tuish_ask_text 'Name' 'world' >"$_tmp" 2>&1 <<'EOF'

EOF
_got=$(cat "$_tmp")
assert_contains "$_got" "${esc}[0;2m[" 'roles: text default bracket'
assert_contains "$_got" "${esc}[0;35mworld" 'roles: text default value'

# A prose cluster colors each option's brackets by default/other.
palette_set prompt_default_bracket 'fg=2'
palette_set prompt_option_bracket 'fg=4'
tuish_prompt 'Start' 'y:es n:o c:ase-by-case' '? ' 1 0 >"$_tmp" 2>&1 <<'EOF'
n
EOF
_got=$(cat "$_tmp")
assert_contains "$_got" "${esc}[0;34m[" 'roles: prose other bracket'
assert_contains "$_got" "${esc}[0;32m[" 'roles: prose default bracket'
assert_contains "$_got" "${esc}[0;2my" 'roles: prose other key'
assert_contains "$_got" "${esc}[0;35mN" 'roles: prose default key'

# A generic override moves an element default; a direct override wins.
palette_set muted 'fg=6 italic'
tuish_prompt 'Pick' 'abc' ': ' 1 0 >"$_tmp" 2>&1 <<'EOF'
b
EOF
assert_contains "$(cat "$_tmp")" "${esc}[0;3;36m[" 'roles: bracket follows @muted'
palette_set prompt_bracket 'bold fg=15'
tuish_prompt 'Pick' 'abc' ': ' 1 0 >"$_tmp" 2>&1 <<'EOF'
b
EOF
assert_contains "$(cat "$_tmp")" "${esc}[0;1;97m[" 'roles: direct element override wins'

test_summary
