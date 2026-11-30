<!--
SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>

SPDX-License-Identifier: ISC
-->

# Boxes (box.sh)

Line-based boxes: glyphs and spaces as printable strings. The module builds
strings only — it never prints — so a box can be captured, diffed, painted
through the palette, or embedded in a larger row.

Source it through the loader:

```sh
_tuish_src_dir=./src
. "$_tuish_src_dir/compat.sh"
tuish_need box
```

`box` pulls `ord` (the shared glyph catalog) and `str` (display width and
repetition).

## Configuration

Module state, read at call time, so an app may switch between calls:

| Call | Values | Default |
|---|---|---|
| `tuish_box_backend` | `unicode` or `ascii` | `unicode` |
| `tuish_box_style` | `light`, `heavy`, `double`, `rounded` | `light` |

An unknown value falls back to Unicode light. Both setters return no output.

## API

| Call | Result |
|---|---|
| `tuish_box_top WIDTH` | `TUISH_BOX_LINE` — top border, WIDTH interior columns |
| `tuish_box_bottom WIDTH` | `TUISH_BOX_LINE` — bottom border |
| `tuish_box_rule WIDTH` | `TUISH_BOX_LINE` — a middle rule with side tees |
| `tuish_box_row WIDTH TEXT [left\|center\|right]` | `TUISH_BOX_LINE` — one content row |
| `tuish_box [TEXT...]` | `TUISH_BOX` — a whole box, one line per argument |

`WIDTH` is the **interior** width in display columns (between the vertical
borders); the drawn line is `WIDTH + 2` columns. Text is measured with
`tuish_str_width`: CJK/emoji count two columns, combining marks zero.

A row wider than `WIDTH` is not truncated — the padding clamps to zero and the
row overflows. Pad or slice with `tuish_str_pad` first when the text is
untrusted.

`tuish_box` sizes itself to the widest argument plus a one-space margin on each
side, left-aligns every row, and joins them with newlines (no trailing
newline).

## Styles and backends

| style | Unicode | ASCII |
|---|---|---|
| `light` | `─ │ ┌ ┐ └ ┘` | `- \| + + + +` |
| `heavy` | `━ ┃ ┏ ┓ ┗ ┛` | `- \| + + + +` |
| `double` | `═ ║ ╔ ╗ ╚ ╝` | `= \| # # # #` |
| `rounded` | `─ │ ╭ ╮ ╰ ╯` | `- \| . . ' '` |

The glyph rows live in `ord.sh` as literal UTF-8; box takes the first eight
(horizontal, vertical, four corners, two tees). `tuish_box_rule` uses the
tees, so it reads `├────┤` (Unicode light) or `+----+` (ASCII light).

```sh
tuish_box 'Hi'
printf '%s\n' "$TUISH_BOX"
```

```
┌────┐
│ Hi │
└────┘
```

The ASCII backend is the `--ascii` byte contract: printable ASCII only, no
escapes. Combine it with `palette_off` for a fully plain transcript.
