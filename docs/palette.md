<!--
SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>

SPDX-License-Identifier: ISC
-->

# Palette — a general, re-themable surface

`src/palette.sh` is a small, general color surface for TUI/CLI tools. It names a
handful of **semantic roles** (`error`, `success`, `warning`, …), composes each
style from independent axes, gates everything with a flag-based on/off, and lets
a project **re-theme** without editing the toolkit.

## Design stance

The roles and their default styles are chosen from **general TUI needs**, not
from any one application. A consumer's own palette (droste's, for example) is a
*guide* and must stay expressible on top of this surface — see the appendix — but
it is not what the surface is designed around.

## Composition

A style has four independent parts:

| part | values |
|---|---|
| color | `0-7` basic, `8-15` bright, `16-255` indexed, `R:G:B` truecolor, `default` |
| attributes | `bold`, `dim`, `italic`, `underline`, `blink`, `reverse`, `strikethrough` |
| fg / bg | one of each, addressed separately |
| reset | always first — every style is absolute, so nothing inherits |

A **spec** is a role name followed by zero or more modifiers:

```sh
palette_code 'error'                 # the role as defined
palette_code 'error bold'            # add an attribute (attributes accumulate)
palette_code 'path fg=12 italic'     # replace the fg, add an attribute
palette_code 'text bg=236'           # add a background
```

`palette_wrap SPEC TEXT` prints `TEXT` in the style and resets after it. With
color off, both helpers emit no escapes and print the text unchanged.

Emission is canonical: `ESC[0;attrs;fg;bgm`, with attributes in SGR order and
only the parts that are present. An unknown token or an invalid color value is
ignored; an unknown role emits nothing.

### Role definitions and references

A role is defined as a spec. `palette_define ROLE SPEC` registers a default and
**first definition wins**, so a module cannot steal another's name:

```sh
palette_define prompt_bracket '@muted'
```

`@name` is a **reference**: the named role's effective style is spliced in at
paint time. That means an element role follows the generic role it references —
`palette_set muted …` moves every `@muted` element — while a direct override of
the element role still wins. References expand at most eight times per style,
which also terminates cycles.

`palette_set ROLE SPEC` overrides a role (or creates one). An override always
beats a definition. Setting an empty spec clears the override.

`palette_roles` lists every known role and its effective spec.

### Raw SGR

A raw SGR string is accepted as the escape hatch for anything the grammar cannot
express:

```sh
palette_set brand '38;5;208'
```

A raw style is emitted verbatim, with no leading reset; modifiers appended to it
are ignored. Everything else remains composable.

### On/off

The on/off state is **flag-based**, not tty/env-based: `palette_on` /
`palette_off`, or `PALETTE_ANSI=0` read once at source time. `NO_COLOR` is
deliberately *not* honored by default — wire it yourself
(`test -n "${NO_COLOR:-}" && palette_off`) if you want it, so default output
stays byte-identical everywhere.

`palette_enabled` is the predicate form, for a backend that must know whether
emitting escape sequences at all is acceptable — the prompt layer's readline
backend uses it, because the line backend is the zero-escape floor.

## The generic roles

| role | spec | meaning |
|---|---|---|
| `error` | `bold fg=1` | bold red — failure / danger |
| `warning` | `bold fg=3` | bold yellow — caution |
| `success` | `bold fg=2` | bold green — success / affirmative |
| `info` | `fg=6` | cyan — neutral info / chrome |
| `accent` | `fg=5` | magenta — keyword / emphasis |
| `path` | `fg=4` | blue — a path / file / link |
| `value` | `bold fg=6` | bold cyan — a value / answer / input |
| `text` | `fg=default` | default foreground |
| `note` | `italic` | italic — explainers / follow-on notes |
| `muted` | `dim` | dim / de-emphasized |
| `strong` | `bold` | bold |
| `label` | `fg=15` | bright white — a field label |
| `heading` | `bold underline` | bold underline |
| `subtitle` | `underline` | underline |
| `title` | `bold fg=4` | bold blue |

Modules add their own element roles (prefixed by the module name) with
`palette_define`. The prompt layer, for example, defines `prompt_bracket`,
`prompt_option`, and friends; see [prompt.md](prompt.md).

## Usage

```sh
. src/palette.sh

palette_wrap error 'boom'            # "boom" in bold red
palette_code success                 # -> "\033[0;1;32m" (or nothing when off)

palette_set error 'fg=9'             # re-theme: bright red, this project's choice
palette_set muted '0;36'             # raw SGR escape hatch
palette_off                          # force plain output
```

## Appendix — droste expressibility check

Droste's installer palette (the COLOR ATOMS block of `installer/ui.sh`) has 57
semantic atoms over 31 SGR strings. Every string is `0 ; {subset of 1,3,4} ;
{30-37 | 90-97}` — no dim, blink, reverse, background, 256-color, or RGB. The
composition axes above therefore cover all of it, with no role collisions:

| droste SGR | atoms | composition |
|---|---|---|
| `0` | RESET, C_GLYPH | `palette_reset` |
| `1;91` | C_ERR C_ARROW C_STOPW | `bold fg=9` |
| `0;31` | C_BADB | `fg=1` |
| `0;33` | C_NOTB C_EXE C_CTR C_DETN | `fg=3` |
| `0;1;3;33` | C_WARNI C_EMBOX | `bold italic fg=3` |
| `1;92` | C_PDEF C_OPTD C_SBUL C_MOPT C_QKEY C_PATHG | `bold fg=10` |
| `0;92` | C_OK C_TGT | `fg=10` |
| `0;32` | C_BRK C_OKB | `fg=2` |
| `0;94` | C_FRAME C_PH C_TIDX | `fg=12` |
| `0;34` | C_TBRK | `fg=4` |
| `0;36` | C_SBOX | `fg=6` |
| `1;94` | C_PALT C_OPTN C_PATHB C_MCAT | `bold fg=12` |
| `1;4;94` | C_SGRP | `bold underline fg=12` |
| `0;95` | C_CMD | `fg=13` |
| `1;95` | C_SVCN | `bold fg=13` |
| `1;3;95` | C_SELP | `bold italic fg=13` |
| `1;3;4;95` | C_DETH | `bold italic underline fg=13` |
| `0;1;3;95` | C_EMLBL | `bold italic fg=13` |
| `1;93` | C_IN C_PORT C_QEXIT | `bold fg=11` |
| `0;37` | C_TEXT C_SHDR | `fg=7` |
| `3;37` | C_SVC C_FILE | `italic fg=7` |
| `0;3;37` | C_QTXT C_STOPT | `italic fg=7` |
| `0;97` | C_LABEL | `fg=15` |
| `1;97` | C_LABEL2 C_SUBJ C_PBRK | `bold fg=15` |
| `1;3;97` | C_STAR | `bold italic fg=15` |
| `0;1;3;37` | C_EMPTH | `bold italic fg=7` |
| `1;4;97` | C_HDR C_EXH | `bold underline fg=15` |
| `4;97` | C_SUB | `underline fg=15` |
| `4;37` | C_SUB2 | `underline fg=7` |
| `1;96` | C_TITLE C_SVAL | `bold fg=14` |
| `0;96` | C_BTITLE | `fg=14` |

Atoms that the toolkit paints are addressed through element roles (one slot per
painted piece), so a client re-themes those with `palette_set` on the element
name; atoms the client paints itself can use the composition directly at its own
call sites. Either way, no droste-specific name enters this toolkit's API.
