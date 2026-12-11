#!/bin/sh
# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# examples/sgr-demo.sh — SGR attributes and colors (sgr.sh).
#
# sgr.sh writes through compat.sh's output primitive when the screen stack is
# not loaded, so this runs as a plain, capturable script. The line layer paints
# through palette.sh instead; see examples/line-demo.sh.

set -eu

#@bundle
_dir="$(cd "$(dirname "$0")" && pwd)"
_tuish_src_dir="${_dir}/../src"
. "$_tuish_src_dir/compat.sh"
tuish_need sgr
#@bundle-end

tuish_bold
printf 'bold\n'
tuish_sgr_reset

tuish_dim
printf 'dim\n'
tuish_sgr_reset

tuish_italic
printf 'italic\n'
tuish_sgr_reset

tuish_underline
printf 'underline\n'
tuish_sgr_reset

tuish_reverse
printf 'reverse\n'
tuish_sgr_reset

tuish_fg 1
printf 'red foreground\n'
tuish_sgr_reset

tuish_bg 4
printf 'blue background\n'
tuish_sgr_reset
