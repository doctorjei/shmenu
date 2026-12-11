#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for tuish_need — setup-time dependency import.
#
# Guard-first is the contract: an already-loaded module is left alone (so
# manual sourcing stays valid), and a missing one is pulled from _tuish_src_dir.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
_tuish_src_dir="$TESTS_DIR/../src"
_tuish_src_dir_abs="$_tuish_src_dir"
. "$TESTS_DIR/lib/test_framework.sh"
. "$_tuish_src_dir/compat.sh"

_tmp=$(mktemp -d)
trap 'rm -rf "$_tmp"' EXIT

printf 'Unit tests: tuish_need module loading\n'

# ─── Standalone module pulls nothing ─────────────────────────────
tuish_need buf
assert_eq "${_tuish_buf_loaded:-}" 1 'need: standalone module loads'
assert_eq "${_tuish_ord_loaded:-}" '' 'need: standalone module pulls no deps'
assert_eq "${_tuish_tui_loaded:-}" '' 'need: standalone module leaves tui alone'

# ─── Errors are loud ─────────────────────────────────────────────
if _msg=$(tuish_need no_such_module 2>&1); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'need: missing module fails'
assert_contains "$_msg" 'module not found' 'need: missing module names the path'

if _msg=$(tuish_need 'bad/name' 2>&1); then _rc=0; else _rc=$?; fi
assert_eq "$_rc" 1 'need: invalid module name fails'
assert_contains "$_msg" 'invalid module name' 'need: invalid name is reported'

# Manual mode: no directory means the caller owns source order, as before.
_saved_src="$_tuish_src_dir"
_tuish_src_dir=''
_saved_mod_path="${_tuish_mod_path:-}"
_tuish_mod_path=''
tuish_need canvas
assert_eq "$?" 0 'need: both paths unset is manual mode'
assert_eq "${_tuish_canvas_loaded:-}" '' 'need: manual mode does not source'
tuish_need buf
assert_eq "$?" 0 'need: loaded module succeeds with _tuish_src_dir unset'
_tuish_src_dir=$_saved_src
_tuish_mod_path=$_saved_mod_path

# ─── Pulling a dep ───────────────────────────────────────────────
tuish_need str
assert_eq "${_tuish_str_loaded:-}" 1 'need: str loads'
assert_eq "${_tuish_ord_loaded:-}" 1 'need: str pulls ord'
assert_eq "$(command -v tuish_str_width || :)" 'tuish_str_width' 'need: str API is present'

# Idempotence: a second pull must not re-run source-time state setup.
_tuish_memo_k0='sentinel'
tuish_need str
assert_eq "$_tuish_memo_k0" 'sentinel' 'need: loaded module is not re-sourced'

# ─── The screen chain ────────────────────────────────────────────
tuish_need draw
assert_eq "${_tuish_draw_loaded:-}" 1 'need: draw loads'
assert_eq "${_tuish_term_loaded:-}" 1 'need: draw pulls term'
assert_eq "${_tuish_tty_loaded:-}" 1 'need: tui pulls tty'
assert_eq "${_tuish_tui_loaded:-}" 1 'need: term pulls tui'
assert_eq "${_tuish_sgr_loaded:-}" 1 'need: term pulls sgr'
assert_eq "${_tuish_str_loaded:-}" 1 'need: term pulls str'
assert_eq "$_tuish_sgr_out" '_tuish_write' 'need: screen chain gives sgr the buffered sink'

# Raw input is never pulled incidentally.
if command -v tuish_read_byte >/dev/null 2>&1; then _raw=present; else _raw=absent; fi
assert_eq "$_raw" 'absent' 'need: draw does not pull raw'
assert_eq "${_tuish_raw_loaded:-}" '' 'need: raw guard stays unset'

# Order-sensitive override: keybind replaces tui's tuish_dispatch stub.
tuish_need keybind
assert_eq "${_tuish_keybind_loaded:-}" 1 'need: keybind loads'
tuish_bind 'x' 'true'
TUISH_EVENT='x'
if tuish_dispatch; then _d=0; else _d=$?; fi
assert_eq "$_d" 0 'need: keybind dispatch wins over the tui stub'

# ─── Sourcing a leaf module directly pulls its chain ─────────────
_res=$( (
	unset _tuish_draw_loaded _tuish_term_loaded _tuish_tui_loaded \
	      _tuish_tty_loaded _tuish_str_loaded _tuish_sgr_loaded _tuish_ord_loaded
	. "$_tuish_src_dir/draw.sh" || exit 1
	_r=''
	test -n "${_tuish_draw_loaded:-}" && _r="${_r}d"
	test -n "${_tuish_term_loaded:-}" && _r="${_r}t"
	test -n "${_tuish_tui_loaded:-}" && _r="${_r}u"
	test -n "${_tuish_tty_loaded:-}" && _r="${_r}y"
	test -n "${_tuish_str_loaded:-}" && _r="${_r}s"
	test -n "${_tuish_sgr_loaded:-}" && _r="${_r}g"
	test -n "${_tuish_ord_loaded:-}" && _r="${_r}o"
	printf '%s' "$_r"
) ) || _res='subshell-failed'
assert_eq "$_res" 'dtuysgo' 'need: sourcing draw.sh pulls term, tui, tty, str, sgr, ord'

# ─── Manual order still works with no _tuish_src_dir ─────────────
_res=$( (
	_tuish_src_dir=''
	unset _tuish_draw_loaded _tuish_term_loaded _tuish_tui_loaded \
	      _tuish_tty_loaded _tuish_str_loaded _tuish_sgr_loaded _tuish_ord_loaded \
	      _tuish_event_loaded _tuish_hid_loaded _tuish_keybind_loaded
	. "$_tuish_src_dir_abs/ord.sh" || exit 1
	. "$_tuish_src_dir_abs/tty.sh" || exit 1
	. "$_tuish_src_dir_abs/tui.sh" || exit 1
	. "$_tuish_src_dir_abs/sgr.sh" || exit 1
	. "$_tuish_src_dir_abs/term.sh" || exit 1
	. "$_tuish_src_dir_abs/str.sh" || exit 1
	. "$_tuish_src_dir_abs/event.sh" || exit 1
	. "$_tuish_src_dir_abs/hid.sh" || exit 1
	. "$_tuish_src_dir_abs/keybind.sh" || exit 1
	printf 'ok'
) ) || _res='subshell-failed'
assert_eq "$_res" 'ok' 'need: manual source order works with _tuish_src_dir unset'

# ─── sgr sourced before tui is re-pointed when tui loads ─────────
_res=$( (
	_tuish_src_dir=$_tuish_src_dir_abs
	unset _tuish_sgr_loaded _tuish_tui_loaded _tuish_str_loaded _tuish_ord_loaded
	unset -f _tuish_write 2>/dev/null || :
	tuish_need sgr || exit 1
	_r=$_tuish_sgr_out
	tuish_need tui || exit 1
	printf '%s %s' "$_r" "$_tuish_sgr_out"
) ) || _res='subshell-failed'
assert_eq "$_res" '_tuish_out _tuish_write' 'need: tui re-points a previously sourced sgr'

# ─── Two roots: the app directory first, the toolkit second ─────
_app_dir="$_tmp/appmods"
mkdir -p "$_app_dir"
cat > "$_app_dir/appfx.sh" <<'EOF'
if test -n "${_tuish_appfx_loaded:-}"; then return 0; fi
_tuish_appfx_loaded=1
tuish_need str
tuish_appfx () { _tuish_tw=abc; tuish_str_width _tuish_tw; printf 'appfx:%s' "$TUISH_SWIDTH"; }
EOF

_res=$( (
	unset _tuish_appfx_loaded _tuish_str_loaded _tuish_ord_loaded
	_tuish_src_dir=$_app_dir
	_tuish_mod_path=$_tuish_src_dir_abs
	tuish_need appfx
	printf '%s/%s/%s' "${_tuish_appfx_loaded:-}" "${_tuish_str_loaded:-}" \
		"$(tuish_appfx)"
) ) || _res='subshell-failed'
assert_eq "$_res" '1/1/appfx:3' 'need: app module loads; its dep comes from the toolkit'

# A name in both roots: the first wins, the later copy warns.
cp "$_tuish_src_dir_abs/palette.sh" "$_app_dir/palette.sh"
printf '_tuish_palette_copy_marker=app\n' >> "$_app_dir/palette.sh"
_res=$( (
	unset _tuish_palette_loaded
	_tuish_src_dir=$_app_dir
	_tuish_mod_path=$_tuish_src_dir_abs
	tuish_need palette
	printf '%s/%s' "${_tuish_palette_loaded:-}" "${_tuish_palette_copy_marker:-}"
) 2>"$_tmp/shadow.err" ) || _res='subshell-failed'
assert_eq "$_res" '1/app' 'need: first root wins on a duplicate name'
assert_contains "$(cat "$_tmp/shadow.err")" 'shadowed' 'need: duplicate name warns'
assert_contains "$(cat "$_tmp/shadow.err")" "$_app_dir/palette.sh" \
	'need: the warning names the winner'

# A name found nowhere names every searched root.
_saved_src="$_tuish_src_dir"
_tuish_src_dir=$_app_dir
_tuish_mod_path=$_tuish_src_dir_abs
if _msg=$(tuish_need no_such_module 2>&1); then _rc=0; else _rc=$?; fi
_tuish_src_dir=$_saved_src
_tuish_mod_path=''
assert_eq "$_rc" 1 'need: missing from both roots fails'
assert_contains "$_msg" "$_app_dir" 'need: missing names the app root'
assert_contains "$_msg" "$_tuish_src_dir_abs" 'need: missing names the toolkit root'

test_summary
