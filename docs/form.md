<!--
SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>

SPDX-License-Identifier: ISC
-->

# Form Layer (form.sh)

Line-based forms: a drawn section hierarchy and a question model that renders a
preamble, optional menu rows, and then the prompt. Everything is printable
output — no cursor movement, no raw mode, no stty — so a run can be captured,
diffed, or rendered with `--ascii` / palette off.

Source it through the loader:

```sh
_tuish_src_dir=./src
. "$_tuish_src_dir/compat.sh"
tuish_need form
```

`form` pulls `box`, `prompt`, `palette`, `str`, and `ord` itself.

## Configuration

Read at call time, so an app may change them between calls.

| Variable | Meaning |
|---|---|
| `TUISH_FORM_WIDTH` | Drawn width in columns. `0` = auto: 78, clamped to `COLUMNS-1` when `COLUMNS` is a number; never below 40. An explicit positive value is honored (and still floored at 40). |
| `TUISH_FORM_SIMPLE` | `1`/`true`/`yes`/`on` renders sections as `**Name**` and banners as `_Title_`, with no rules. |

The current **box backend** chooses Unicode vs ASCII (`tuish_box_backend
ascii|unicode`): it selects the section divider, the banner glyphs, and the
status markers. The **palette** switch (`palette_on` / `palette_off` or
`PALETTE_ANSI`) controls color; with color off every function prints plain
text and no escape sequences.

## Sections and hierarchy

```sh
tuish_section 'Network' intro      # divider; intro gives the name the bolder role
tuish_sub 'How should the box reach the network?'
tuish_subhdr 'Ports'               # a grouping line inside the section
tuish_explain 'Longer prose...'    # wrapped italic explainer
tuish_hdr 'Title'                  # plain bold header, no indent
```

- `tuish_section NAME [intro]` prints a blank line, then `── Name ─────…`. The
  divider always uses the **light** glyph for the current backend (`─` or `-`),
  independent of the banner weights. In simple mode it prints `**Name**`.
- `tuish_sub TEXT [intro]` prints a blank line and an indented underlined line.
- `tuish_subhdr TEXT` prints a blank line and an indented bold underlined line.
- `tuish_explain TEXT` prints a blank line and the text wrapped to the form
  width, indented two spaces, in the `note` (italic) role. Embedded newlines
  are hard breaks; a blank input line prints a blank line.
- `tuish_hdr TEXT` prints a plain bold line with no indent and no leading blank.

### Banner

```sh
tuish_banner 'Summary'            # double-ruled in Unicode
tuish_banner 'Summary' bold       # heavy-ruled
tuish_banner 'Summary' bold 40    # grow the inner width to at least 40
```

A three-line titled box. Droste's weights: Unicode double-ruled normally and
heavy when `bold`; ASCII uses the rounded `.'` row. The title is painted
separately from the frame. `TUISH_BANNER_W` is the outer width of the last
banner drawn. Simple mode prints `  _Title_`.

### Status rows, lists, subnotes

```sh
tuish_status_ok   'podman found'
tuish_status_note 'rootless may need tweaks'
tuish_status_bad  'stty missing'
tuish_status_hint 'install coreutils'
```

Status rows are two spaces, a marker, one space, then the text in the
success / warning / error role. Unicode markers are `✅`, `🔶`, `🚨`; ASCII uses
`[ok]` and `[!!]`. `tuish_status_hint` lines up under the text (five spaces in
Unicode, seven in ASCII).

```sh
tuish_name_list accent alpha beta        # [alpha, beta], no trailing newline
tuish_subnote 'a follow-on note'         # "  `-> a follow-on note", blank line after
```

`tuish_name_list ROLE NAME...` prints inline: brackets and separators in the
body role, the names in `ROLE`. It prints no newline. `tuish_subnote` prints an
indented note with a red arrow and a blank line after it.

## Question model

The question is a **register-then-run** block, the same shape as
`tuish_host_begin` / `tuish_host_slot` / `tuish_host_commit`:

```sh
tuish_question_begin PROMPT OPTIONS [SUFFIX] [DEFAULT_ENTRY] [LOOPED] [INVALID_MSG]
tuish_question_preamble TEXT
tuish_question_item LETTER LABEL [TAIL]
tuish_question_ask
```

The begin arguments are in `tuish_prompt`'s order (`SUFFIX` before
`DEFAULT_ENTRY`). `begin` resets the block; `preamble` and `item` accumulate;
`ask` renders and reads, then deactivates the block. `INVALID_MSG` follows
`tuish_prompt`: printed to stderr on invalid input, and an explicitly empty
value suppresses it (silent re-prompt).

The **option string is the source of truth**, exactly as in `tuish_prompt`.
`OPTIONS` accepts either grammar: the key run (`'bph'`) or labeled
`KEY:LABEL` tokens (`'y:es n:o c:ase-by-case'`, which renders the prose
cluster `[y]es, [N]o, or [c]ase-by-case`). Item letters are checked against the
resolved **keys**, never the labels, so `a` is not a valid item letter for
`c:ase-by-case`.

Menu rows are an optional display layer: an itemless question is just
`begin` → `ask` (plus any preamble). Item letters must be one lowercase
`[a-z0-9]`, must appear in `OPTIONS`'s keys (either case there is accepted), and must
be unique; otherwise the call prints a message to stderr and returns 1. The
default row is derived from `DEFAULT_ENTRY`; its letter is capitalized for
display, like the prompt's cluster.

Example:

```sh
tuish_section 'Network' intro
tuish_sub 'How should the box reach the network?'
tuish_question_begin 'Choose a mode' 'bph' ': ' 1
tuish_question_preamble 'Bridge shares the host network; ports publishes only the selected ones.'
tuish_question_item b 'Bridge' 'share the host network'
tuish_question_item p 'Ports' 'publish selected ports'
tuish_question_item h 'Host-only' 'no external access'
tuish_question_ask
```

With `TUISH_FORM_WIDTH=40` and color off:

```

── Network ─────────────────────────────

  How should the box reach the network?

  Bridge shares the host network; ports
  publishes only the selected ones.
  [b]Bridge     share the host network
  [P]Ports      publish selected ports
  [h]Host-only  no external access
  Choose a mode [b/P/h]:
```

Tails share a column: the widest label plus two spaces. Labels and tails are
stored as US/RS-delimited records, so they may contain spaces and newlines but
not the control bytes `0x1F` and `0x1E`. The preamble accumulates; separate
`tuish_question_preamble` calls are separated by a blank line and wrapped by
`tuish_explain`.

### Question kinds

All kinds share the preamble and `ask`; only a choice question accepts items.

```sh
tuish_question_begin      PROMPT OPTIONS [SUFFIX] [DEFAULT_ENTRY] [LOOPED] [INVALID_MSG]
tuish_question_begin_yn   PROMPT [DEFAULT_ENTRY=0]
tuish_question_begin_text PROMPT [DEFAULT]
tuish_question_begin_path PROMPT [DEFAULT]
```

`ask` dispatches to `tuish_prompt`, `tuish_ask_yn`, `tuish_ask_text`, or
`tuish_ask_path` respectively, and clears the result registers that do not
apply to the kind.

### Results

After `tuish_question_ask`:

| Kind | Registers |
|---|---|
| choice | `TUISH_PROMPT_RESULT` / `TUISH_PROMPT_CHOICE`, plus `TUISH_QUESTION_LABEL` / `TUISH_QUESTION_TAIL` for the chosen row (empty on quit/eof or when that option has no row) |
| yn | `TUISH_PROMPT_RESULT` / `TUISH_PROMPT_CHOICE` / `TUISH_PROMPT_BOOL` |
| text, path | `TUISH_PROMPT_RESULT` / `TUISH_PROMPT_TEXT` |

`ask` returns the prompt's status: 0 for a choice / quit / text answer, 1 at
EOF. A looped prompt repaints invalid input rather than returning.

### Caller rules

- **Do not call `ask` in `$( … )`.** The results live in caller variables, and
  a command substitution is a subshell that discards them.
- `compat.sh` sets `set -e`; guard a call when EOF matters (`if
  tuish_question_ask; then …`).
- A question block is single-use: `ask` deactivates it; `begin` again before
  declaring more items.
- Item letters are lowercase; `OPTIONS` may use either case. The default's
  display letter is capitalized by the renderer.

## Theme

Painting goes through palette roles only:

| piece | role |
|---|---|
| section frame | `muted` |
| section name / intro | `label` / `strong` |
| subtitle / intro subtitle | `subtitle` / `muted` |
| subheader | `heading` |
| explainer | `note` |
| header | `strong` |
| banner frame / title / bold title | `muted` / `title` / `heading` |
| status ok / note / bad | `success` / `warning` / `error` |
| menu default / other / brackets / tail | `accent` / `text` / `muted` / `muted` |

Use `palette_set ROLE SGR` to re-theme. Droste's exact shades are a separate
palette pass.

## Example

`examples/form-demo.sh` shows a section, a preamble, menu rows, and the prompt;
feed it an answer to run non-interactively:

```sh
printf 'p\n' | sh examples/form-demo.sh
```
