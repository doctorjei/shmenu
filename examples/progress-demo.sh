#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# examples/progress-demo.sh — the line-layer progress bar: the repaint line and
# the append-only block, Unicode and ASCII.
#
# Output only: no timers, forks, raw mode, or cursor movement. The repaint line
# is drawn with REPAINT=0, so every frame is a newline and the transcript is
# deterministic and capturable.

set -eu

#@bundle
_dir="$(cd "$(dirname "$0")" && pwd)"
_tuish_src_dir="${_dir}/../src"
. "$_tuish_src_dir/compat.sh"
tuish_need progress
#@bundle-end

tuish_fnfix

# ─── Repaint line: frames, one per line ──────────────────────────
TUISH_PROGRESS_REPAINT=0
tuish_progress_backend unicode

printf 'repaint line (unicode):\n'
for _pct in 0 25 50 75 100
do
	tuish_progress_draw 60 "$_pct" 'download image' "  ${_pct}%"
done

printf '\nnarrow width drops the bar:\n'
tuish_progress_draw 20 50 'download' '  50%'

tuish_progress_backend ascii
printf '\nrepaint line (ascii):\n'
for _pct in 20 60 100
do
	tuish_progress_draw 60 "$_pct" 'download image' "  ${_pct}%"
done
tuish_progress_backend unicode

# ─── Append block: size known (marks) ────────────────────────────
# The header tag right-aligns to EDGE (indent + 50 + 2 by default); a full
# block closes on that same column, so the caller's tag lands in its column.
printf '\nappend block: marks (ascii):\n'
tuish_progress_backend ascii
tuish_progress_block_begin marks 'podman pull' '(6.0 GiB)'
for _pct in 5 18 34 51 67 83 94 100
do
	tuish_progress_block_mark "$_pct"
done
tuish_progress_block_finish
printf ' [OK]\n'

# ─── Append block: size unknown (dots) ───────────────────────────
# An annotated dot closes its row; finish prints the final annotation in
# square brackets and reports the column it stopped on.
printf '\nappend block: dots (unicode):\n'
tuish_progress_backend unicode
tuish_progress_block_begin dots 'waiting for registry' '(Size: ???)'
tuish_progress_block_dot
tuish_progress_block_dot '3m, 1.2 GiB'
tuish_progress_block_dot
tuish_progress_block_dot
tuish_progress_block_finish '5m, 2.4 GiB'
printf ' [OK]\n'
