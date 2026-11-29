<!--
SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>

SPDX-License-Identifier: ISC
-->

# Palette — a general, re-themable surface

`src/palette.sh` is a small, general color surface for TUI/CLI tools. It names a
handful of **semantic roles** (`error`, `success`, `warning`, …), gates them with a
flag-based on/off, and lets a project **re-theme** the colors without editing the
toolkit.

## Design stance

The roles and their default colors are chosen from **general TUI needs**, not from
any one application. A consumer's own palette (droste's, for example) is a *guide*
and must stay expressible on top of this surface — see the appendix — but it is not
what the surface is designed around.

## The roles

| role | SGR | meaning |
|---|---|---|
| `error` | `1;31` | bold red — failure / danger |
| `warning` | `1;33` | bold yellow — caution |
| `success` | `1;32` | bold green — success / affirmative |
| `info` | `36` | cyan — neutral info / chrome |
| `accent` | `35` | magenta — keyword / emphasis |
| `path` | `34` | blue — a path / file / link |
| `value` | `1;36` | bold cyan — a value / answer / input |
| `text` | `0` | default foreground |
| `note` | `3` | italic — explainers / follow-on notes |
| `muted` | `2` | dim / de-emphasized |
| `strong` | `1` | bold |
| `label` | `97` | bright white — a field label |
| `heading` | `1;4` | bold underline |
| `subtitle` | `4` | underline |
| `title` | `1;34` | bold blue |

## Usage

```sh
. src/palette.sh

palette_wrap error 'boom'         # "boom" in bold red
palette_code success              # -> "\033[1;32m" (or nothing when off)

palette_set error '0;31'          # re-theme: dark red, this project's choice
palette_off                       # force plain output (flag-based, deterministic)
```

The on/off state is **flag-based**, not tty/env-based: `palette_on`/`palette_off`,
or `PALETTE_ANSI=0` read once at source time. `NO_COLOR` is deliberately *not*
honoured by default — wire it yourself (`test -n "${NO_COLOR:-}" && palette_off`)
if you want it, so default output stays byte-identical everywhere.

`palette_set ROLE SGR` overrides a role at runtime (stored in a per-role variable);
a project that needs a whole custom palette can set every role this way, or source
its own role table instead. The exact role names are the stable API; the colors
are the swappable part.

`palette_enabled` is the predicate form of the on/off state (rc 0 when on), for a
backend that must know whether emitting escape sequences at all is acceptable —
the prompt layer's readline backend uses it, because the line backend is the
zero-escape floor.

## Appendix — droste expressibility check

To confirm the surface is general enough, here is droste's installer palette
(the COLOR ATOMS block of `installer/ui.sh`, 57 semantic atoms → 31 SGR
strings) expressed on top of it.
This is a **validation example**, not the design spec. An atom listed before a `·`
shares a role's exact shade; after a `·` it needs a `palette_set` (or a
`tuish_style`/`tuish_sgr` call) to reproduce byte-for-byte.

| droste atom | SGR | expressed as |
|---|---|---|
| RESET, C_GLYPH | `0` | `palette_reset` / `text` |
| C_ERR C_ARROW C_STOPW | `1;91` | `palette_set error 1;91` |
| C_BADB | `0;31` | `palette_set error 0;31` |
| C_NOTB C_EXE C_CTR C_DETN | `0;33` | `palette_set warning 0;33` |
| C_WARNI C_EMBOX | `0;1;3;33` | `palette_set warning 0;1;3;33` |
| C_PDEF C_OPTD C_SBUL C_MOPT C_QKEY C_PATHG | `1;92` | `palette_set success 1;92` |
| C_OK C_TGT | `0;92` | `palette_set success 0;92` |
| C_BRK C_OKB | `0;32` | `palette_set success 0;32` |
| C_FRAME C_PH C_TIDX | `0;94` | `palette_set info 0;94` |
| C_TBRK | `0;34` | `palette_set info 0;34` |
| C_SBOX | `0;36` | `palette_set info 0;36` |
| C_PALT C_OPTN C_PATHB C_MCAT | `1;94` | `palette_set path 1;94` |
| C_SGRP | `1;4;94` | `palette_set path 1;4;94` |
| C_CMD | `0;95` | `palette_set accent 0;95` |
| C_SVCN | `1;95` | `palette_set accent 1;95` |
| C_SELP | `1;3;95` | `palette_set accent 1;3;95` |
| C_DETH | `1;3;4;95` | `palette_set accent 1;3;4;95` |
| C_EMLBL | `0;1;3;95` | `palette_set accent 0;1;3;95` |
| C_IN C_PORT C_QEXIT | `1;93` | `palette_set value 1;93` |
| C_TEXT C_SHDR | `0;37` | `palette_set text 0;37` |
| C_SVC C_FILE | `3;37` | `palette_set muted 3;37` |
| C_QTXT C_STOPT | `0;3;37` | `palette_set muted 0;3;37` |
| C_LABEL | `0;97` | `palette_set label 0;97` |
| C_LABEL2 C_SUBJ C_PBRK | `1;97` | `palette_set strong 1;97` |
| C_STAR | `1;3;97` | `palette_set strong 1;3;97` |
| C_EMPTH | `0;1;3;37` | `palette_set muted 0;1;3;37` |
| C_HDR C_EXH | `1;4;97` | `palette_set heading 1;4;97` |
| C_SUB | `4;97` | `palette_set subtitle 4;97` |
| C_SUB2 | `4;37` | `palette_set subtitle 4;37` |
| C_TITLE C_SVAL | `1;96` | `palette_set title 1;96` |
| C_BTITLE | `0;96` | `palette_set title 0;96` |

`CR` (`\r`) and `EL` (`\e[K`) are cursor/erase plumbing, not color — they belong
to a repaint/drawing layer, out of scope here.

Every one of droste's 57 atoms is therefore expressible — via a role + one
`palette_set`, or a raw `tuish_style` — without any droste-specific name entering
this toolkit's API. That is the point: the surface is general; droste is a client.
