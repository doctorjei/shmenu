<!--
SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>

SPDX-License-Identifier: ISC
-->

# Progress (progress.sh)

Line-based progress in two forms, taken from droste's installer pull bar:

- a **repaint line** — a stateless string drawn over itself with `\r`;
- an **append block** — incremental printable output for pipes, logs, and dumb
  terminals.

Everything is printable output: no cursor positioning, no raw mode, no stty,
no timers, no forks, and no color. The caller owns throttling, the drawn width,
the label, the tail and the tag; the module owns the ink.

Source it through the loader:

```sh
_tuish_src_dir=./src
. "$_tuish_src_dir/compat.sh"
tuish_need progress
```

`progress` pulls `str` (display width and repetition) and `ord` through it. It
never touches `tui`, `term` or `raw`.

## Visual contract

### Repaint line

```
<indent><label>  <fill…><empty…><tail>
```

- `indent` is `TUISH_PROGRESS_INDENT`, default two spaces (the prompt and form
  default); an empty value means no indent.
- Bar length `n = WIDTH − indent − 2 − label − tail`, capped at
  `TUISH_PROGRESS_MAX` (40). Filled cells are `n·pct/100`, floored; the rest
  are empty. There are no brackets.
- If `n < TUISH_PROGRESS_MIN` (8) the bar is **dropped** and the line becomes
  `<indent><label><tail>`. The tail supplies its own leading spaces, as in
  droste.
- Glyphs are `▓`/`░` (Unicode, the default) or `#`/`-` (ASCII); select with
  `tuish_progress_backend ascii|unicode`, or set the two variables directly.
  Glyph cells are assumed to be one display column (droste's pair is).
- Percent is validated as a non-negative integer and clamped to 0–100; 100 is
  the final frame. Invalid input reads as 0.

`WIDTH` is the drawn width in display columns. `LABEL` and `TAIL` are measured
by `tuish_str_width`, so a CJK or emoji label costs its real columns.

### Append block

```
<label><padding>(<size>)          ← tag right-aligned to EDGE
[
<fill>…                           ← one mark per percent, 50 a row
 <fill>…]                         ← continuation row: one space after indent
```

In dots mode (unknown total) each dot is one elapsed minute (the caller's
clock), annotations are right-aligned as `(elapsed, size)`, and the final
annotation uses square brackets:

```
<label><padding>(<size>)
[
..                    (3m, 1.2 GiB)
 ..                   [5m, 2.4 GiB] [OK]
```

- Indent applies to every row. The continuation row's extra space is
  structural: it aligns the fill under the opening `[`.
- `EDGE` is the right edge of the header tag and the annotation area. It
  defaults to `indent + TUISH_PROGRESS_MARKS_ROW + 2` — the column just past a
  full marks row — so a 100-mark block closes exactly on it.
- The block writes **no newline** at finish. `TUISH_PROGRESS_COLS` is the
  display column it stopped on; the caller pads from there to its tag column
  and prints the tag (`[OK]`, `[ERROR]`, …).

## Configuration

Read at call time, so an app may change them between calls. A block's `EDGE` is
fixed by `begin`; its other geometry follows the live configuration.

| Variable | Default | Meaning |
|---|---|---|
| `TUISH_PROGRESS_INDENT` | `'  '` | Leading indent, every line and row. `''` = none. |
| `TUISH_PROGRESS_FILL` | `▓` | Filled-bar glyph (also the marks glyph). |
| `TUISH_PROGRESS_EMPTY` | `░` | Empty-bar glyph. |
| `TUISH_PROGRESS_MAX` | `40` | Bar cap in cells. |
| `TUISH_PROGRESS_MIN` | `8` | Narrowest drawable bar; below it the bar is dropped. |
| `TUISH_PROGRESS_MARKS_ROW` | `50` | Marks per block row. |
| `TUISH_PROGRESS_REPAINT` | `1` | `1`/`true`/`yes`/`on` = `\r` in place; else newline. |
| `TUISH_PROGRESS_ERASE` | `1` | `1`/`true`/`yes`/`on` = `ESC[K` after a repaint; else space-pad to `WIDTH`. |

`TUISH_PROGRESS_REPAINT` and `TUISH_PROGRESS_ERASE` affect only
`tuish_progress_draw`; the string builders never emit escapes.

## Repaint line

```sh
tuish_progress_line WIDTH PERCENT [LABEL] [TAIL]   # -> TUISH_PROGRESS_LINE
tuish_progress_draw WIDTH PERCENT [LABEL] [TAIL]   # prints
```

`tuish_progress_line` is a pure builder: the result is a function of the
arguments plus configuration, and it is left in `TUISH_PROGRESS_LINE`.

`tuish_progress_draw` prints it. With `REPAINT` on it writes `\r`, the line,
then `ESC[K` (`ERASE` on) or spaces to `WIDTH` (`ERASE` off), so a shorter
latter frame cannot leave older ink behind. With `REPAINT` off it prints the
line and a newline, which is the form for pipes and captured runs.

```sh
TUISH_PROGRESS_REPAINT=0
for pct in 0 25 50 75 100; do
	tuish_progress_draw 60 "$pct" 'download image' "  ${pct}%"
done
```

```
  download image  ░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░░  0%
  download image  ▓▓▓▓▓▓▓▓▓░░░░░░░░░░░░░░░░░░░░░░░░░░░░  25%
  …
```

Caller text is literal: `%` and `\` in a label or tail are not format
directives.

## Append block

```sh
tuish_progress_block_begin MODE LABEL SIZE_TAG [EDGE]  # MODE: marks|dots
tuish_progress_block_mark PERCENT                      # marks mode
tuish_progress_block_dot [ANNOTATION]                  # dots mode
tuish_progress_block_finish [ANNOTATION]               # -> TUISH_PROGRESS_COLS
```

One block at a time; a block is single-use. `begin` prints the header (the tag
right-aligned to `EDGE`, the label flush after the indent) and the opening `[`.
An unknown `MODE` is treated as `marks`. `SIZE_TAG` is caller-formatted, e.g.
`(6.0 GiB)`; the module only right-aligns it.

**Marks.** `tuish_progress_block_mark PERCENT` emits only the marks not yet
printed, one per percent, `MARKS_ROW` to a row; continuation rows carry the
one-space structural prefix. Repeating a percent is a no-op. Reaching 100
closes the block with `]`; `finish` also closes an early block.

**Dots.** `tuish_progress_block_dot` emits one `.`. With an `ANNOTATION` it is
wrapped in `(…)`, right-aligned to `EDGE`, and closes the row; the next dot
starts a continuation row. A dot that no longer fits — including its
annotation's reserved room — wraps to a continuation row first, so ordinary
rows never overrun `EDGE`; an annotation wider than the whole row prints
anyway. Annotation text is caller-formatted and printed literally.

**Finish.** `tuish_progress_block_finish` is **idempotent**: the first call
records `TUISH_PROGRESS_COLS` and every later call is a no-op. In marks mode it
closes a still-open `]`. A final `ANNOTATION` is wrapped in `[…]` and
right-aligned to `EDGE`, on a fresh row when the previous row was closed by an
annotation.

Marks and dots on a finished block are no-ops, as are all three calls before
`begin`.

```sh
tuish_progress_block_begin marks 'podman pull' '(6.0 GiB)'
for pct in 5 18 34 67 100; do tuish_progress_block_mark "$pct"; done
tuish_progress_block_finish
printf ' [OK]\n'
```

```
  podman pull                                (6.0 GiB)
  [##################################################
   ##################################################] [OK]
```

## Caller responsibilities

- **Width and labels**: choose `WIDTH`, the label, and the tail. Droste pads
  its own tail to a fixed width so the bar cannot change length mid-run; that
  is app policy, not a module rule.
- **Throttling** and the clock: the module never sleeps or reads the time.
  Dots are one call per minute, decided by the caller.
- **Tags and columns**: after `finish`, pad from `TUISH_PROGRESS_COLS` to your
  tag column; the block itself does not know the tag text.
- **Repaint vs capture**: switch `TUISH_PROGRESS_REPAINT` off when stdout is a
  pipe, a log, or a terminal without carriage-return handling. In that form the
  append block is the better fit.

## Example

`examples/progress-demo.sh` renders both forms and both backends; it is
deterministic and needs no terminal:

```sh
sh examples/progress-demo.sh
```
