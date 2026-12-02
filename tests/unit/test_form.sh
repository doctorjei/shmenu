#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for the line-based form layer: section hierarchy and the
# register-then-run question model. Rendering is checked with palette off and a
# fixed width, so the expected strings are plain characters.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
. "$TESTS_DIR/lib/test_framework.sh"

PALETTE_ANSI=0
export PALETTE_ANSI
TUISH_FORM_WIDTH=40

_tuish_src_dir="$TESTS_DIR/../src"
. "$_tuish_src_dir/compat.sh"
tuish_need form
tuish_fnfix

_tmp="${TMPDIR:-/tmp}/shmenu-test-form.$$"
trap 'rm -f "$_tmp"' 0

printf 'Unit tests: form layer (sections / question)\n'

# ─── Section hierarchy ───────────────────────────────────────────
_tuish_repeat '─' 29; _fill=$_tuish_rep
assert_eq "$(tuish_section 'Network')" "
── Network ${_fill}" 'section: divider bytes'

TUISH_FORM_SIMPLE=1
assert_eq "$(tuish_section 'Network')" "
**Network**" 'section: simple form'
TUISH_FORM_SIMPLE=0

assert_eq "$(tuish_sub 'How should the box reach the network?')" "
  How should the box reach the network?" 'sub: indent and blank line'

assert_eq "$(tuish_subhdr 'Ports')" "
  Ports" 'subhdr: heavier grouping line'

assert_eq "$(tuish_hdr 'Title')" 'Title' 'hdr: plain header'

assert_eq "$(tuish_explain 'alpha beta gamma delta epsilon zeta eta theta iota kappa')" "
  alpha beta gamma delta epsilon zeta
  eta theta iota kappa" 'explain: wraps to the form width'

# ─── Banner ──────────────────────────────────────────────────────
_tuish_repeat '═' 4; _bars=$_tuish_rep
tuish_banner 'Hi' >"$_tmp"
assert_eq "$(cat "$_tmp")" "
  ╔${_bars}╗
  ║ Hi ║
  ╚${_bars}╝" 'banner: double-ruled by default'
assert_eq "$TUISH_BANNER_W" 6 'banner: exposes its outer width'

_tuish_repeat '━' 4; _bars=$_tuish_rep
assert_eq "$(tuish_banner 'Hi' bold)" "
  ┏${_bars}┓
  ┃ Hi ┃
  ┗${_bars}┛" 'banner: bold uses the heavy rule'

TUISH_FORM_SIMPLE=1
assert_eq "$(tuish_banner 'Hi')" "
  _Hi_" 'banner: simple form'
TUISH_FORM_SIMPLE=0

tuish_box_backend ascii
_tuish_repeat '-' 4; _bars=$_tuish_rep
assert_eq "$(tuish_banner 'Hi')" "
  .${_bars}.
  | Hi |
  '${_bars}'" 'banner: ASCII uses the rounded rule'
tuish_box_backend unicode

# ─── Status rows, lists, subnotes ────────────────────────────────
assert_eq "$(tuish_status_ok 'podman found')" '  ✅ podman found' 'status: ok row'
assert_eq "$(tuish_status_note 'rootless may need...')" '  🔶 rootless may need...' 'status: note row'
assert_eq "$(tuish_status_bad 'stty missing')" '  🚨 stty missing' 'status: bad row'
assert_eq "$(tuish_status_hint 'install coreutils')" '     install coreutils' 'status: hint aligns under the text'

tuish_box_backend ascii
assert_eq "$(tuish_status_ok 'ok')" '  [ok] ok' 'status: ASCII ok marker'
assert_eq "$(tuish_status_note 'note')" '  [!!] note' 'status: ASCII note marker'
assert_eq "$(tuish_status_bad 'bad')" '  [!!] bad' 'status: ASCII bad marker'
assert_eq "$(tuish_status_hint 'hint')" '       hint' 'status: ASCII hint indent'
tuish_box_backend unicode

assert_eq "$(tuish_name_list accent alpha beta)" '[alpha, beta]' 'list: inline names'
assert_eq "$(tuish_subnote 'check it')" '  `-> check it' 'subnote: arrow and indent'

# ─── Question: preamble, rows, prompt, answer mapping ────────────
tuish_question_begin 'Which option' 'bph' ': ' 1
tuish_question_preamble 'Some context before the menu.'
tuish_question_item b 'Bridge' 'share the host network'
tuish_question_item p 'Ports' 'publish selected ports'
tuish_question_item h 'Host-only' 'no external access'
tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
h
EOF
assert_eq "$TUISH_PROMPT_RESULT" choice 'question: result is choice'
assert_eq "$TUISH_PROMPT_CHOICE" h 'question: chosen letter'
assert_eq "$TUISH_QUESTION_LABEL" 'Host-only' 'question: row label mapped'
assert_eq "$TUISH_QUESTION_TAIL" 'no external access' 'question: row tail mapped'
assert_eq "$(cat "$_tmp")" '
  Some context before the menu.
  [b]Bridge     share the host network
  [P]Ports      publish selected ports
  [h]Host-only  no external access
  Which option [b/P/h]: ' 'question: preamble, aligned rows and prompt'

# ─── Question: no items, no preamble ─────────────────────────────
tuish_question_begin 'Proceed' 'yn' '? ' 0
tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
y
EOF
assert_eq "$TUISH_PROMPT_CHOICE" y 'itemless: choice'
assert_eq "$(cat "$_tmp")" '  Proceed [Y/n]? ' 'itemless: prompt only'
assert_eq "$TUISH_QUESTION_LABEL" '' 'itemless: no label'
assert_eq "$TUISH_QUESTION_TAIL" '' 'itemless: no tail'

# ─── Question: multi-paragraph preamble ──────────────────────────
tuish_question_begin 'Pick' 'ab' ': ' 0
tuish_question_preamble 'First paragraph.'
tuish_question_preamble 'Second paragraph.'
tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
a
EOF
assert_eq "$(cat "$_tmp")" '
  First paragraph.

  Second paragraph.
  Pick [A/b]: ' 'question: paragraphs keep a blank line between'

# ─── Question: yes/no with a preamble ────────────────────────────
tuish_question_begin_yn 'Proceed' 0
tuish_question_preamble 'This explains the prompt.'
tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
y
EOF
assert_eq "$TUISH_PROMPT_RESULT" choice 'yn: result is choice'
assert_eq "$TUISH_PROMPT_BOOL" 1 'yn: bool set'
assert_eq "$(cat "$_tmp")" '
  This explains the prompt.
  Proceed [Y/n]? ' 'yn: preamble + prompt'

# ─── Question: text and path ─────────────────────────────────────
tuish_question_begin_text 'Name' 'def'
tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
value
EOF
assert_eq "$TUISH_PROMPT_RESULT" text 'text: result is text'
assert_eq "$TUISH_PROMPT_TEXT" value 'text: answer'
assert_eq "$(cat "$_tmp")" '  Name [def]: ' 'text: prompt with default'

tuish_question_begin_text 'Name'
tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
value
EOF
assert_eq "$(cat "$_tmp")" '  Name: ' 'text: prompt without default'

tuish_question_begin_path 'Path' '~/x'
tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
/tmp/y
EOF
assert_eq "$TUISH_PROMPT_TEXT" /tmp/y 'path: answer'
assert_eq "$(cat "$_tmp")" '  Path [~/x]: ' 'path: prompt'
assert_eq "$TUISH_PROMPT_COMPLETE" '' 'path: completion hint restored'

tuish_question_begin_yn 'Proceed' 0
if _err=$(tuish_question_item y 'Yes' 2>&1); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'non-choice: items rejected'
assert_contains "$_err" 'only for choice' 'non-choice: item message'

# ─── Question: labeled OPTIONS render the prose cluster ──────────
tuish_question_begin 'Start servers' 'y:es n:o c:ase-by-case' '? ' 1
tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
y
EOF
assert_eq "$TUISH_PROMPT_CHOICE" y 'labeled: choice is the key'
assert_eq "$(cat "$_tmp")" '  Start servers [y]es, [N]o, or [c]ase-by-case? ' \
	'labeled: prose cluster from the form question'

# Item letters are tested against the KEYS, never the labels: 'a' and 'e'
# occur inside "case-by-case" / "yes" but are not options.
tuish_question_begin 'Pick' 'y:es n:o c:ase-by-case'
if _err=$(tuish_question_item a 'Alpha' 2>&1); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'labeled: letter in a label is not an option'
assert_contains "$_err" 'not in OPTIONS' 'labeled: membership message'
tuish_question_item c 'Case-by-case'
tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
c
EOF
assert_eq "$TUISH_PROMPT_CHOICE" c 'labeled: item answer'
assert_eq "$TUISH_QUESTION_LABEL" 'Case-by-case' 'labeled: item label mapped'
assert_eq "$(cat "$_tmp")" '  [c]Case-by-case
  Pick [Y]es, [n]o, or [c]ase-by-case: ' 'labeled: row then prose cluster'

tuish_question_begin 'Pick' 'yy:es'
if _err=$(tuish_question_item y 'Yes' 2>&1); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'labeled: malformed OPTIONS refused'
assert_contains "$_err" 'malformed OPTIONS' 'labeled: malformed OPTIONS message'

# ─── Validation ──────────────────────────────────────────────────
if _err=$(tuish_question_begin 'Pick' '' 2>&1); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'validation: empty options rejected'
assert_contains "$_err" 'OPTIONS is empty' 'validation: empty options message'

if _err=$(tuish_question_begin 'Pick' 'ab' ': ' x 2>&1); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'validation: non-numeric default rejected'
assert_contains "$_err" 'DEFAULT_ENTRY' 'validation: default message'

tuish_question_begin 'Pick' 'ab' ': ' 0
if _err=$(tuish_question_item z 'Zed' 2>&1); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'validation: letter not in options'
assert_contains "$_err" 'not in OPTIONS' 'validation: membership message'

tuish_question_item a 'A'
if _err=$(tuish_question_item a 'Again' 2>&1); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'validation: duplicate letter'
assert_contains "$_err" 'duplicate item letter' 'validation: duplicate message'

tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
a
EOF
if _err=$(tuish_question_item b 'After ask' 2>&1); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'validation: item before begin rejected'
assert_contains "$_err" 'begin first' 'validation: begin-first message'

# ─── Element roles (palette on) ──────────────────────────────────
esc=$(printf '\033')
palette_on
tuish_question_begin 'Pick' 'ab' ': ' 1
tuish_question_item a 'Alpha'
tuish_question_item b 'Beta'
tuish_question_ask >"$_tmp" 2>&1 <<'EOF'
b
EOF
_got=$(cat "$_tmp")
assert_contains "$_got" "${esc}[0;2m[" 'menu: bracket is muted'
assert_contains "$_got" "${esc}[0;35mB" 'menu: default row is accent'
assert_contains "$_got" "${esc}[0;39ma" 'menu: other row is body text'

tuish_status_ok 'fine' >"$_tmp" 2>&1
assert_contains "$(cat "$_tmp")" "${esc}[0;1;32m fine" 'status: ok is success'

# A generic override moves an element default; a direct override wins.
palette_set success 'fg=6 italic'
tuish_status_ok 'fine' >"$_tmp" 2>&1
assert_contains "$(cat "$_tmp")" "${esc}[0;3;36m fine" 'status: follows @success'
palette_set form_status_ok 'bold fg=15'
tuish_status_ok 'fine' >"$_tmp" 2>&1
assert_contains "$(cat "$_tmp")" "${esc}[0;1;97m fine" 'status: element override wins'

test_summary
