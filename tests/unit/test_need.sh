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
tuish_need palette
assert_eq "${_tuish_palette_loaded:-}" 1 'need: standalone module loads'
assert_eq "${_tuish_ord_loaded:-}" '' 'need: standalone module pulls no deps'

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
tuish_need progress
assert_eq "$?" 0 'need: both paths unset is manual mode'
assert_eq "${_tuish_progress_loaded:-}" '' 'need: manual mode does not source'
tuish_need palette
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

# ─── The line chain ──────────────────────────────────────────────
tuish_need form
assert_eq "${_tuish_form_loaded:-}" 1 'need: form loads'
assert_eq "${_tuish_box_loaded:-}" 1 'need: form pulls box'
assert_eq "${_tuish_prompt_loaded:-}" 1 'need: form pulls prompt'
assert_eq "${_tuish_palette_loaded:-}" 1 'need: form pulls palette'
assert_eq "${_tuish_str_loaded:-}" 1 'need: box pulls str'
assert_eq "${_tuish_ord_loaded:-}" 1 'need: str pulls ord'

tuish_need progress
assert_eq "${_tuish_progress_loaded:-}" 1 'need: progress loads'
assert_eq "${_tuish_str_loaded:-}" 1 'need: progress shares str'

# Sourcing a leaf module directly pulls its chain.
_res=$( (
	unset _tuish_form_loaded _tuish_box_loaded _tuish_prompt_loaded \
	      _tuish_palette_loaded _tuish_str_loaded _tuish_ord_loaded
	. "$_tuish_src_dir/form.sh" || exit 1
	_r=''
	test -n "${_tuish_form_loaded:-}" && _r="${_r}f"
	test -n "${_tuish_box_loaded:-}" && _r="${_r}b"
	test -n "${_tuish_prompt_loaded:-}" && _r="${_r}p"
	test -n "${_tuish_palette_loaded:-}" && _r="${_r}a"
	test -n "${_tuish_str_loaded:-}" && _r="${_r}s"
	test -n "${_tuish_ord_loaded:-}" && _r="${_r}o"
	printf '%s' "$_r"
) ) || _res='subshell-failed'
assert_eq "$_res" 'fbpaso' 'need: sourcing form.sh pulls box, prompt, palette, str, ord'

# ─── Manual order still works with no _tuish_src_dir ─────────────
_res=$( (
	_tuish_src_dir=''
	unset _tuish_form_loaded _tuish_box_loaded _tuish_prompt_loaded \
	      _tuish_palette_loaded _tuish_str_loaded _tuish_ord_loaded \
	      _tuish_progress_loaded
	. "$_tuish_src_dir_abs/ord.sh" || exit 1
	. "$_tuish_src_dir_abs/str.sh" || exit 1
	. "$_tuish_src_dir_abs/palette.sh" || exit 1
	. "$_tuish_src_dir_abs/box.sh" || exit 1
	. "$_tuish_src_dir_abs/prompt.sh" || exit 1
	. "$_tuish_src_dir_abs/form.sh" || exit 1
	. "$_tuish_src_dir_abs/progress.sh" || exit 1
	printf 'ok'
) ) || _res='subshell-failed'
assert_eq "$_res" 'ok' 'need: manual source order works with _tuish_src_dir unset'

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
