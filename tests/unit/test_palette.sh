#!/bin/sh

# SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>
#
# SPDX-License-Identifier: ISC

# Unit tests for the palette composition engine: the generic roles, the
# independent axes (attributes, fg, bg), absolute emission, overrides,
# references, raw SGR, no-rejection, and the role registry.

set -euf

TESTS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
. "$TESTS_DIR/lib/test_framework.sh"

. "$TESTS_DIR/../src/palette.sh"

esc=$(printf '\033')

printf 'Unit tests: palette composition\n'

# ── generic roles ────────────────────────────────────────────────
assert_eq "$(palette_code error)"     "${esc}[0;1;31m" 'role: error'
assert_eq "$(palette_code warning)"   "${esc}[0;1;33m" 'role: warning'
assert_eq "$(palette_code success)"   "${esc}[0;1;32m" 'role: success'
assert_eq "$(palette_code info)"      "${esc}[0;36m"   'role: info'
assert_eq "$(palette_code accent)"    "${esc}[0;35m"   'role: accent'
assert_eq "$(palette_code path)"      "${esc}[0;34m"   'role: path'
assert_eq "$(palette_code value)"     "${esc}[0;1;36m" 'role: value'
assert_eq "$(palette_code text)"      "${esc}[0;39m"   'role: text'
assert_eq "$(palette_code note)"      "${esc}[0;3m"    'role: note'
assert_eq "$(palette_code muted)"     "${esc}[0;2m"    'role: muted'
assert_eq "$(palette_code strong)"    "${esc}[0;1m"    'role: strong'
assert_eq "$(palette_code label)"     "${esc}[0;97m"   'role: label'
assert_eq "$(palette_code heading)"   "${esc}[0;1;4m"  'role: heading'
assert_eq "$(palette_code subtitle)"  "${esc}[0;4m"    'role: subtitle'
assert_eq "$(palette_code title)"     "${esc}[0;1;34m" 'role: title'

# ── independent axes ─────────────────────────────────────────────
assert_eq "$(palette_code 'error bold')"          "${esc}[0;1;31m"     'call: attribute is idempotent'
assert_eq "$(palette_code 'path bold')"           "${esc}[0;1;34m"     'call: attribute adds weight'
assert_eq "$(palette_code 'path fg=12')"          "${esc}[0;94m"       'call: fg replaces'
assert_eq "$(palette_code 'path fg=12 italic')"   "${esc}[0;3;94m"     'call: fg replaces, attribute adds'
assert_eq "$(palette_code 'text bg=1')"           "${esc}[0;39;41m"    'call: bg basic'
assert_eq "$(palette_code 'text bg=9')"           "${esc}[0;39;101m"   'call: bg bright'
assert_eq "$(palette_code 'text bg=236')"         "${esc}[0;39;48;5;236m" 'call: bg indexed'
assert_eq "$(palette_code 'text fg=1:2:3')"       "${esc}[0;38;2;1;2;3m" 'call: fg truecolor'
assert_eq "$(palette_code 'text bg=4:5:6')"       "${esc}[0;39;48;2;4;5;6m" 'call: bg truecolor'
assert_eq "$(palette_code 'text fg=default')"     "${esc}[0;39m"       'call: fg default'
assert_eq "$(palette_code 'text fg=wat')"         "${esc}[0;39m"       'call: invalid fg ignored'
assert_eq "$(palette_code 'text bold dim italic underline blink reverse strikethrough')" \
	"${esc}[0;1;2;3;4;5;7;9;39m" 'call: all seven attributes, canonical order'

# ── no rejection ─────────────────────────────────────────────────
assert_eq "$(palette_code 'error nonsense')" "${esc}[0;1;31m" 'no-reject: unknown token ignored'
assert_eq "$(palette_code '')" '' 'no-reject: empty spec emits nothing'
assert_eq "$(palette_code 'no_such_role')" '' 'no-reject: unknown role emits nothing'

# ── on / off ─────────────────────────────────────────────────────
palette_off
assert_eq "$(palette_code error)" '' 'off: code empty'
assert_eq "$(palette_wrap error boom)" 'boom' 'off: wrap is verbatim'
if palette_enabled; then _pe=on; else _pe=off; fi
assert_eq "$_pe" off 'off: predicate'
palette_on
if palette_enabled; then _pe=on; else _pe=off; fi
assert_eq "$_pe" on 'on: predicate'

assert_eq "$(palette_wrap error boom)" "${esc}[0;1;31mboom${esc}[0m" 'wrap: style + reset'
assert_eq "$(palette_wrap no_such_role boom)" 'boom' 'wrap: unknown role is verbatim'
assert_eq "$(palette_reset)" "${esc}[0m" 'reset'

# ── definitions and overrides ────────────────────────────────────
palette_define myrole 'fg=1'
assert_eq "$(palette_code myrole)" "${esc}[0;31m" 'define: registers'
palette_define myrole 'fg=2'
assert_eq "$(palette_code myrole)" "${esc}[0;31m" 'define: first definition wins'
palette_set myrole 'fg=3'
assert_eq "$(palette_code myrole)" "${esc}[0;33m" 'set: override wins'
palette_set myrole ''
assert_eq "$(palette_code myrole)" "${esc}[0;31m" 'set: empty clears the override'
palette_set client_role 'bold fg=4'
assert_eq "$(palette_code client_role)" "${esc}[0;1;34m" 'set: client can add a role'

# ── raw SGR ──────────────────────────────────────────────────────
palette_set raw_role '1;91'
assert_eq "$(palette_code raw_role)" "${esc}[1;91m" 'raw: emitted verbatim'
assert_eq "$(palette_code 'raw_role bold')" "${esc}[1;91m" 'raw: modifiers ignored'

# ── references ───────────────────────────────────────────────────
palette_define base_role 'fg=2'
palette_define elem_role '@base_role bold'
assert_eq "$(palette_code elem_role)" "${esc}[0;1;32m" 'ref: expands'
palette_set base_role 'fg=5'
assert_eq "$(palette_code elem_role)" "${esc}[0;1;35m" 'ref: follows the referenced override'
palette_set elem_role 'fg=6'
assert_eq "$(palette_code elem_role)" "${esc}[0;36m" 'ref: element override wins'

palette_define raw_base '7;91'
palette_define elem_raw '@raw_base bold'
assert_eq "$(palette_code elem_raw)" "${esc}[0;1m" 'ref: raw reference is skipped'

palette_define cyc_a '@cyc_b'
palette_define cyc_b '@cyc_a'
assert_eq "$(palette_code cyc_a)" "${esc}[0m" 'ref: cycle terminates'

# ── registry ─────────────────────────────────────────────────────
_roles=$(palette_roles)
assert_contains "$_roles" 'error' 'roles: generic role listed'
assert_contains "$_roles" 'myrole' 'roles: module role listed'

test_summary
