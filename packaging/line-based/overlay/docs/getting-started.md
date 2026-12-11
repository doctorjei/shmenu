<!--
SPDX-FileCopyrightText: 2026 Alexandre Gomes Gaigalas <alganet@gmail.com>

SPDX-License-Identifier: ISC
-->

# Getting Started

shmenu is a line-based UI toolkit for POSIX-ish shells. It builds menus,
prompts, forms, boxes and progress bars as **printable output** — no cursor
positioning, no alternate screen, no raw mode, no stty. A run can be captured,
diffed and replayed, which is what an installer needs.

## Quick Start

```sh
#!/bin/sh
_dir="$(cd "$(dirname "$0")" && pwd)"
_tuish_src_dir="${_dir}/../src"
. "$_tuish_src_dir/compat.sh"
tuish_need form
tuish_fnfix

tuish_section 'Network' intro
tuish_sub 'How should the box reach the network?'

tuish_question_begin 'Choose a mode' 'bph' ': ' 1
tuish_question_item b 'Bridge' 'share the host network'
tuish_question_item p 'Ports' 'publish selected ports'
tuish_question_item h 'Host-only' 'no external access'
tuish_question_ask

printf '\nchosen: %s\n' "$TUISH_QUESTION_LABEL"
```

`tuish_need form` pulls `box`, `prompt`, `palette`, `str` and `ord` in the
order each declares. `tuish_fnfix` is the ksh93 scoping fix and is a no-op
everywhere else (see [compatibility.md](compatibility.md#ksh93)).

Run it interactively, or feed an answer on stdin:

```sh
printf 'p\n' | sh example.sh
```

## The Model

Every module either **builds a string** or **writes one**:

- `box.sh` and `str.sh` build; their results sit in `TUISH_BOX`,
  `TUISH_BOX_LINE`, `TUISH_SPADDED`, and so on.
- `palette.sh` paints: `palette_wrap SPEC TEXT` prints TEXT in the role's style
  (optionally plus modifiers) and a reset, or prints it verbatim when color is
  off.
- `prompt.sh`, `form.sh` and `progress.sh` write directly.

There is no screen state to initialize or tear down. Nothing in the line layer
reads or changes terminal modes, so an app is just a script that prints and
reads a line.

**Determinism:** set `PALETTE_ANSI=0` (or call `palette_off`) and
`tuish_box_backend ascii` to produce a byte-stream with no escapes at all.
Every output path in the line layer is capturable.

## Loading Modules

Source `compat.sh` first. Everything else is loaded through `tuish_need`:

```sh
_tuish_src_dir=./src
. "$_tuish_src_dir/compat.sh"
tuish_need form
tuish_fnfix
```

- With `_tuish_src_dir` set, a missing module is sourced from
  `$_tuish_src_dir/MODULE.sh`, and its own `tuish_need` line pulls its
  dependencies. `_tuish_mod_path` adds colon-separated fallback directories;
  the first match wins and a later copy is reported as shadowed.
- With both variables unset, `tuish_need` is **manual mode**: it skips
  unloaded modules and the caller owns the source order.
- An already-loaded module (its `_tuish_<name>_loaded` guard) is left alone,
  so repeated pulls are cheap.
- Call `tuish_fnfix` once after the last `tuish_need`. On ksh93 it makes the
  framework's `local` actually scope; elsewhere it returns immediately.

### Module table

| Module        | Provides                                            | Depends on            |
|---------------|-----------------------------------------------------|-----------------------|
| `compat.sh`   | shell options, output, loader, probes               | --                    |
| `ord.sh`      | ASCII lookup tables, box glyph catalog              | `compat.sh`           |
| `str.sh`      | string ops, Unicode width, pad, repeat              | `ord.sh`              |
| `palette.sh`  | semantic SGR roles, on/off, re-theming (standalone) | --                    |
| `box.sh`      | boxes as printable strings                          | `ord.sh`, `str.sh`    |
| `prompt.sh`   | choice, yes/no, text, path prompts                  | `palette.sh`          |
| `form.sh`     | sections, status rows, question builder             | `box.sh`, `prompt.sh`, `palette.sh` |
| `progress.sh` | repaint line, append block                          | `str.sh`              |

## Strings and Width

`str.sh` measures display columns, not bytes: ASCII is 1, CJK and fullwidth
characters are 2, combining marks are 0.

```sh
text='日本語 hello'
tuish_str_width text        # TUISH_SWIDTH = 10
tuish_str_pad text 14       # TUISH_SPADDED, exactly 14 columns
tuish_str_repeat '-' 40     # TUISH_SREPEATED
```

`tuish_str_width` and the other readers take a **variable name**, so they can
return an answer without a subshell. See [str.md](str.md).

## Boxes

```sh
tuish_box 'shmenu' 'a line-based UI toolkit'
printf '%s\n' "$TUISH_BOX"

tuish_box_style heavy
tuish_box_backend ascii
tuish_box 'ascii mode'
printf '%s\n' "$TUISH_BOX"
```

Four styles (`light`, `heavy`, `double`, `rounded`) × two backends
(`unicode`, `ascii`). A box is always printable glyphs plus spaces. See
[box.md](box.md).

## Palette

Roles are general and re-themable:

```sh
palette_wrap success '  success   the service started'
palette_wrap warning '  warning   the disk is slow'
palette_wrap error   '  error     something broke'

palette_set error 'bold fg=9' # re-theme one role (raw SGR strings also work)
palette_off                   # plain text from here on
```

Color is off when `PALETTE_ANSI` is `0`/`false`/`off` at source time, or after
`palette_off`; `palette_on` turns it back on. With color off every function
prints plain text and no escape sequences. See [palette.md](palette.md).

## Prompts

```sh
tuish_prompt      'Which option' 'abc' ': ' 1   # one call; result in TUISH_PROMPT_*
tuish_ask_choice  'Which option' 'abc'
tuish_ask_yn      'Proceed'
tuish_ask_text    'Your name' 'anonymous'
tuish_ask_path    'Directory'
```

A prompt reads one line from stdin. On bash, with stdin a terminal and the
palette on, the **readline backend** is selected automatically: arrows edit,
TAB fills a choice's default, and TAB completes paths. Every other shell — and
every captured run — uses the line backend.

For captured runs, `TUISH_PROMPT_ECHO=1` echoes each answer into the output, so
a transcript shows what was typed; the prompt registers are listed in
[prompt.md](prompt.md).

## Forms

`form.sh` is the layer above prompt/box/palette:

```sh
tuish_section 'Network' intro
tuish_sub 'How should the box reach the network?'
tuish_explain 'Longer prose is wrapped to the form width.'
tuish_status_ok 'podman found'
tuish_banner 'Summary'

tuish_question_begin 'Choose a mode' 'bph' ': ' 1
tuish_question_preamble 'Bridge shares the host network.'
tuish_question_item b 'Bridge' 'share the host network'
tuish_question_ask
```

Sections and banners follow the current box backend. The question is
register-then-run: `begin` resets, `preamble`/`item` accumulate, `ask` renders
and reads. `TUISH_FORM_WIDTH` controls the drawn width (default 78, clamped to
the terminal when `COLUMNS` is set). See [form.md](form.md).

## Progress

```sh
TUISH_PROGRESS_REPAINT=0          # one line per frame, for pipes and captures
tuish_progress_draw 60 40 'download' '  40%'

tuish_progress_block_begin marks 'podman pull' '(6.0 GiB)'
tuish_progress_block_mark 100
tuish_progress_block_finish
printf ' [OK]\n'
```

The repaint line is a string builder plus a `\r`/erase draw helper; the append
block emits incremental marks (or dots for an unknown total) and reports the
column it stopped on. See [progress.md](progress.md).

## ANSI and ASCII

- `PALETTE_ANSI=0` or `palette_off` — no SGR anywhere.
- `tuish_box_backend ascii` — `+ - |` boxes instead of Unicode.
- Both are deterministic; a captured run with both off is pure printable
  ASCII.

## Examples

```sh
sh examples/line-demo.sh      # boxes, palette roles, the ASCII backend
sh examples/form-demo.sh      # section, question, prompt (feed an answer)
sh examples/progress-demo.sh  # repaint line and append block
```

## Packaging

`scripts/bundle.sh` inlines an app and its module closure into one file; the
app marks its loading region with `#@bundle` / `#@bundle-end`. `scripts/pack.sh`
then shrinks the artifact with levels `-1..4` and two deliveries. See
[bundling.md](bundling.md).

## Testing

```sh
sh tests/run_tests.sh --unit            # bash, zsh, ksh, mksh, busybox
sh tests/run_tests.sh --unit dash       # dash is the floor
sh tests/run_tests.sh --integration     # needs tmux (readline prompt test)
```

Every module has a unit suite; packaging has its own. A new module gets one.
