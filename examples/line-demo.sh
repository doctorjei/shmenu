#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# examples/line-demo.sh — the line-based kit wired together.
#
# Output only: no raw mode, stty, or cursor movement. Everything either BUILDS a string
# (tuish_box, tuish_str_*) or paints one through the palette; the result is deterministic
# and capturable (`--ascii`, `--no-ansi`).
#
# Run from any POSIX shell:  sh examples/line-demo.sh

set -eu

#@bundle
_dir="$(cd "$(dirname "$0")" && pwd)"
_tuish_src_dir="${_dir}/../src"
. "$_tuish_src_dir/compat.sh"
tuish_need box palette
#@bundle-end

# ksh93: make the framework's `local` scope, as a shipped app does.
tuish_fnfix

# ─── Title: a box, colored through the palette's `heading` role ──
tuish_box 'shmenu' 'a line-based UI toolkit'
palette_wrap heading "$TUISH_BOX"
printf '\n'

# ─── Status lines: palette roles (semantic, re-themable) ──────────
palette_wrap success '  success   the service started'
printf '\n'
palette_wrap warning '  warning   the disk is slow'
printf '\n'
palette_wrap error   '  error     something broke'
printf '\n'

# ─── The four box styles (box.sh) ─────────────────────────────────
palette_wrap strong 'box styles:'
printf '\n'
for _style in light heavy double rounded
do
	tuish_box_style "$_style"
	tuish_box "$_style"
	printf '%s\n' "$TUISH_BOX"
done

# ─── ASCII backend: the `--ascii` byte contract ───────────────────
tuish_box_backend ascii
tuish_box_style light
tuish_box 'ascii mode'
printf '%s\n' "$TUISH_BOX"
