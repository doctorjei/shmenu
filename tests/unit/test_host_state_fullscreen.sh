#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for host-process state hygiene (compat.sh must not leak)
#
# Each case runs in a subshell so `_tuish_compat_loaded` never carries into the
# next one: the guards below are about a FRESH load. The parent stays `-euf`
# (the suite's own choice); the subshells set the host state they want to test.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$TESTS_DIR/../src"
. "$TESTS_DIR/lib/test_framework.sh"

# e/u/f letters present in $-, in that order (other flags ignored).
_state () {
	_s=''
	case $- in *e*) _s="${_s}e";; esac
	case $- in *u*) _s="${_s}u";; esac
	case $- in *f*) _s="${_s}f";; esac
	printf '%s' "$_s"
}

# ── After load: options ──────────────────────────────────────────
got=$(
	set +e +u +f
	unset LC_ALL LC_CTYPE; LANG=C.utf8
	_tuish_src_dir="$SRC"; . "$SRC/compat.sh"
	_state
)
assert_eq "$got" '' 'opts: e/u/f off at load stay off'

got=$(
	set -euf
	_tuish_src_dir="$SRC"; . "$SRC/compat.sh"
	_state
)
assert_eq "$got" 'euf' 'opts: e/u/f on at load stay on'

# ── After load: locale ───────────────────────────────────────────
got=$(
	set +e +u +f
	unset LC_ALL LC_CTYPE; LANG=C.utf8
	_tuish_src_dir="$SRC"; . "$SRC/compat.sh"
	printf '%s|%s|%s' "${LC_ALL-UNSET}" "${LC_CTYPE-UNSET}" "${LANG-UNSET}"
)
assert_eq "$got" 'UNSET|UNSET|C.utf8' 'locale: unset stays unset, LANG untouched'

got=$(
	set +e +u +f
	LC_ALL=C.utf8; export LC_ALL
	unset LC_CTYPE; LANG=C.utf8
	_tuish_src_dir="$SRC"; . "$SRC/compat.sh"
	printf '%s|%s' "$LC_ALL" "${LC_CTYPE-UNSET}"
)
assert_eq "$got" 'C.utf8|UNSET' 'locale: set value restored, unset stays unset'

# ── After a call: no state left behind ───────────────────────────
got=$(
	set +e +u +f
	unset LC_ALL LC_CTYPE; LANG=C.utf8
	_tuish_src_dir="$SRC"; . "$SRC/compat.sh"
	tuish_need str
	_v='x'
	tuish_str_width _v
	printf '%s|%s|%s' "$TUISH_SWIDTH" "$(_state)" "${LC_ALL-UNSET}"
)
assert_eq "$got" '1||UNSET' 'call: opts and locale restored after tuish_str_width'

# ── Width is computed in bytes even under a UTF-8 host ───────────
got=$(
	set +e +u +f
	unset LC_ALL LC_CTYPE; LANG=C.utf8
	_tuish_src_dir="$SRC"; . "$SRC/compat.sh"
	tuish_need str
	_v='日本'; tuish_str_width _v; printf '%s ' "$TUISH_SWIDTH"
	_v='a—b'; tuish_str_width _v; printf '%s ' "$TUISH_SWIDTH"
	_v='✅ ok'; tuish_str_width _v; printf '%s' "$TUISH_SWIDTH"
)
assert_eq "$got" '4 3 4' 'width: CJK/latin/emoji columns under UTF-8 host'

# ── Globbing ON must not rewrite explainer prose ─────────────────
# droste's repro: a CWD file matching a prose token used to replace it.
_tmp=$(mktemp -d)
out=$(
	cd "$_tmp" || exit 1
	touch Xstored zData
	set +e +u +f
	unset LC_ALL LC_CTYPE; LANG=C.utf8
	_tuish_src_dir="$SRC"; . "$SRC/compat.sh"
	tuish_need form
	palette_off; TUISH_FORM_WIDTH=78
	tuish_explain "*Data will be *stored at <base>."
) || :
assert_contains "$out" '*Data will be *stored at <base>.' 'glob-on: explainer prose is literal'
if test -n "$_tmp"; then rm -rf "$_tmp"; fi

# ── Full-tree byte paths under a UTF-8 host ─────────────────────
# `read -n1` counts characters under UTF-8; the reader must pin C so a
# multibyte keystroke arrives one BYTE at a time. Only shells with `read -n`
# can exercise this (dash has neither -n nor -k; its dd tier is tested in
# test_tty.sh).
if printf 'x\n' | { IFS= read -r -n 1 _hs_v 2>/dev/null; [ "$_hs_v" = x ]; }
then
	got=$(
		unset LC_ALL LC_CTYPE; LANG=C.utf8
		_tuish_src_dir="$SRC"; . "$SRC/compat.sh"
		. "$SRC/raw.sh"
		_tuish_raw_mode=full _tuish_read_n=1
		printf '日本' | { tuish_read_byte; LC_ALL=C; printf '%d' "${#_tuish_byte}"; }
	)
	assert_eq "$got" '1' 'read: full-mode read is one byte under UTF-8'
fi

# The full-screen path: `_tuish_get_byte` (tui.sh) is defined by _tuish_init_io.
got=$(
	unset LC_ALL LC_CTYPE; LANG=C.utf8
	_tuish_src_dir="$SRC"; . "$SRC/compat.sh"
	tuish_need tui
	if _tuish_init_io 2>/dev/null
	then
		printf '日本' | { _tuish_get_byte; LC_ALL=C; printf '%d' "${#_tuish_byte}"; }
	else
		printf 'skip'
	fi
)
if test "$got" != 'skip'
then assert_eq "$got" '1' 'tui: _tuish_get_byte is one byte under UTF-8'; fi

# Base64 must encode the UTF-8 BYTES (日 = e6 97 a5 -> 5pel), not characters.
got=$(
	set +e +u +f
	unset LC_ALL LC_CTYPE; LANG=C.utf8
	_tuish_src_dir="$SRC"; . "$SRC/compat.sh"
	tuish_need clip
	tuish_b64 '日'
	printf '%s|%s' "$TUISH_B64" "${LC_ALL-UNSET}"
)
assert_eq "$got" '5pel|UNSET' 'b64: multibyte payload encoded per byte; locale restored'

test_summary
