#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests: the line-based package generated from main.
#
# scripts/line-based.sh must produce the same tree every time: the full-screen
# files gone, the overlay applied, markers stripped, the README index
# regenerated, and no build-time source left behind.

set -eu

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$TESTS_DIR/.." && pwd)"
. "$TESTS_DIR/lib/test_framework.sh"

# test_framework turns zsh globbing off to keep the POSIX suites honest; this
# suite inspects generated directories, so it needs the glob back.
if test -n "${ZSH_VERSION:-}"; then setopt GLOB; fi

printf 'Unit tests: line-based package generation\n'

_tmp="${TMPDIR:-/tmp}/shmenu-test-line-based.$$"
rm -rf "$_tmp"
mkdir -p "$_tmp"
trap 'rm -rf "$_tmp"' 0

_exists () { if test -e "$1"; then printf 'yes'; else printf 'no'; fi; }
_names_of () { for _n in "$1"/*; do test -e "$_n" || continue; printf '%s\n' "${_n##*/}"; done | sort; }

# TUISH_TEST_REF lets a developer test an uncommitted tree through a temporary
# commit object; CI and normal runs use HEAD.
_ref="${TUISH_TEST_REF:-HEAD}"
# Run the generator under the shell being tested, not always /bin/sh.
_shell="${TUISH_TEST_SHELL:-sh}"

# ─── Generate ────────────────────────────────────────────────────
_tree="$_tmp/tree"
if $_shell "$ROOT/scripts/line-based.sh" --out "$_tree" --ref "$_ref" \
	> "$_tmp/out" 2> "$_tmp/err"
then _rc=0
else _rc=$?
fi
assert_eq "$_rc" 0 'generator: exits 0'
assert_eq "$(cat "$_tmp/out")" '' 'generator: silent on success'
assert_eq "$(cat "$_tmp/err")" '' 'generator: no stderr on success'

# ─── The shipped module surface ──────────────────────────────────
assert_eq "$(_names_of "$_tree/src" | tr '\n' ' ')" \
	'box.sh compat.sh form.sh ord.sh palette.sh progress.sh prompt.sh str.sh ' \
	'package: carries exactly the eight line modules'
assert_eq "$(_exists "$_tree/src/tui.sh")" no 'package: no tui.sh'
assert_eq "$(_exists "$_tree/src/tty.sh")" no 'package: no tty.sh'

assert_eq "$(_names_of "$_tree/docs" | tr '\n' ' ')" \
	'box.md bundling.md compat.md compatibility.md form.md getting-started.md ord.md palette.md progress.md prompt.md str.md ' \
	'package: carries exactly the line docs'

assert_eq "$(_exists "$_tree/examples/line-demo.sh")" yes 'package: line-demo present'
assert_eq "$(_exists "$_tree/examples/editor.sh")" no 'package: full-screen example removed'
assert_eq "$(_exists "$_tree/examples/sgr-demo.sh")" no 'package: sgr-demo removed'

# ─── Tests: shared suites in, full-screen companions out ────────
assert_eq "$(_exists "$_tree/tests/unit/test_need.sh")" yes 'package: shared need suite present'
assert_eq "$(_exists "$_tree/tests/unit/test_need_fullscreen.sh")" no 'package: fullscreen companion removed'
assert_eq "$(_exists "$_tree/tests/unit/test_prompt.sh")" yes 'package: line prompt suite present'
assert_eq "$(_exists "$_tree/tests/unit/test_tui.sh")" no 'package: full-screen suite removed'
assert_eq "$(_exists "$_tree/tests/integration/test_prompt_readline.sh")" yes 'package: readline integration test present'
assert_eq "$(_exists "$_tree/tests/integration/test_editor.sh")" no 'package: other integration test removed'

# ─── Overlay and markers ─────────────────────────────────────────
assert_eq "$(sed -n 's/^# //p' "$_tree/README.md" | head -n 1)" shmenu 'package: overlay README applied'
assert_eq "$(_exists "$_tree/packaging")" no 'package: packaging sources removed'
assert_eq "$(_exists "$_tree/scripts/line-based.sh")" no 'package: generator removed'
assert_eq "$(_exists "$_tree/tests/unit/test_line_based.sh")" no 'package: generator test removed'
assert_eq "$(_exists "$_tree/.github")" no 'package: repo CI removed'
assert_eq "$(_exists "$_tree/scripts/release.sh")" no 'package: repo release script removed'

_marked=$(grep -rl '#@full-only' "$_tree" 2>/dev/null || :)
assert_eq "$_marked" '' 'package: no full-only marker survives'
assert_eq "$(grep -c 'raw-input probes' "$_tree/docs/compat.md" || :)" 0 \
	'package: compat full-only block stripped'
assert_eq "$(grep -c 'start_tuish_session' "$_tree/tests/lib/tmux_helpers.sh" || :)" 0 \
	'package: tmux full-only helpers stripped'
assert_eq "$(grep -c 'send_hex' "$_tree/tests/lib/tmux_helpers.sh" || :)" 1 \
	'package: tmux shared helper kept'

# ─── Generated documentation index ───────────────────────────────
if grep -q '#@docs-index' "$_tree/README.md"
then _idx=present
else _idx=absent
fi
assert_eq "$_idx" absent 'package: docs index markers replaced'
_missing=''
for _d in "$_tree"/docs/*.md
do
	_b=${_d##*/}
	grep -q "(docs/$_b)" "$_tree/README.md" || _missing="$_missing $_b"
done
assert_eq "$_missing" '' 'package: every shipped doc is in the README index'

# ─── Every generated script parses under sh ─────────────────────
_bad=0
for _f in "$_tree"/src/*.sh "$_tree"/examples/*.sh "$_tree"/scripts/*.sh \
	"$_tree"/tests/run_tests.sh
do
	sh -n "$_f" || _bad=$((_bad + 1))
done
assert_eq "$_bad" 0 'package: every generated script parses'

# ─── Determinism ─────────────────────────────────────────────────
_tree2="$_tmp/tree2"
$_shell "$ROOT/scripts/line-based.sh" --out "$_tree2" --ref "$_ref" \
	> /dev/null 2>&1 || :
_diff=$(diff -r "$_tree" "$_tree2" 2>&1 || :)
assert_eq "$_diff" '' 'package: two generations are identical'

test_summary
