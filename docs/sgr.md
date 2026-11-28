<!--
SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>

SPDX-License-Identifier: ISC
-->

# SGR Color and Style (sgr.sh)

Low-level SGR writers for colors and text attributes. Source after `compat.sh`
and `ord.sh`; for the screen stack, source after `tui.sh`.

```sh
. ./src/compat.sh
. ./src/ord.sh
. ./src/sgr.sh
```

## Output sink

The sink is chosen once, at source time:

- if `_tuish_write` already exists (the screen stack is loaded), writes go
  through tui's buffer;
- otherwise writes go straight through `compat.sh`'s `_tuish_out`.

This keeps full-screen output coalesced while letting line-oriented code use the
same primitives without sourcing the screen stack.

## Text Attributes

| Function              | SGR Code | Description                     |
|-----------------------|----------|---------------------------------|
| `tuish_bold`          | 1        | Bold / increased intensity      |
| `tuish_dim`           | 2        | Dim / decreased intensity       |
| `tuish_italic`        | 3        | Italic                          |
| `tuish_underline`     | 4        | Underline                       |
| `tuish_blink`         | 5        | Blink                           |
| `tuish_reverse`       | 7        | Reverse video (swap fg/bg)      |
| `tuish_strikethrough` | 9        | Strikethrough                   |
| `tuish_sgr CODE`      | any      | Set arbitrary SGR attribute     |
| `tuish_sgr_reset`     | 0        | Reset all attributes and colors |

Attributes are cumulative until `tuish_sgr_reset` is called.

### Combined Style

| Function                            | Description                                     |
|-------------------------------------|-------------------------------------------------|
| `tuish_style [attrs] [fg=N] [bg=N]` | Reset + apply attributes and colors in one call |

Accepts any combination of attribute names (`bold`, `dim`, `italic`, `underline`,
`blink`, `reverse`, `strikethrough`) and `fg=`/`bg=` color values. Colors accept
0-7 (basic), 8-15 (bright), 16-255 (256-palette), or `R:G:B` (truecolor).

```sh
tuish_style bold fg=1              # bold red
tuish_style italic underline fg=45 bg=0  # italic underlined magenta on black
tuish_style fg=255:128:0           # truecolor orange foreground
```

### Sequence Builders (batched rendering)

Each writer above has a `*_seq` twin that builds the SGR escape into the
variable `TUISH_SEQ` instead of writing it:

| Function                                | Builds                                    |
|-----------------------------------------|-------------------------------------------|
| `tuish_fg_seq VALUE`                    | Foreground color (same forms as `tuish_fg`) |
| `tuish_bg_seq VALUE`                    | Background color (same forms as `tuish_bg`) |
| `tuish_sgr_seq CODE`                    | Arbitrary SGR attribute                   |
| `tuish_sgr_reset_seq`                   | Reset all attributes and colors           |
| `tuish_style_seq [attrs] [fg=N] [bg=N]` | Combined style (same forms as `tuish_style`) |

A render loop can assemble a whole row as one string — appending `TUISH_SEQ`
only when the color/style *changes* — and emit it with a single `tuish_print`,
instead of paying one write call per colored cell. On slow interpreters the
per-frame call count dominates render cost, so dense output gets several times
faster.

The built sequence uses a literal ESC byte (not `\033`), so it passes through
`tuish_print`'s backslash/`%` escaping untouched and can be safely embedded in
a row string that also carries arbitrary text.

## Colors

`tuish_fg VALUE` and `tuish_bg VALUE` set the foreground/background through one
smart entry point each. VALUE accepts every color form:

| VALUE      | Meaning                                                      |
|------------|--------------------------------------------------------------|
| `0`-`7`    | Basic color (black red green yellow blue magenta cyan white) |
| `8`-`15`   | Bright color (bright black … bright white)                   |
| `16`-`255` | 256-color palette (16-231 = 6×6×6 cube, 232-255 = grayscale) |
| `R:G:B`    | Truecolor, each component 0-255 (e.g. `255:128:0`)           |
| `default`  | Reset just this role to the terminal default                 |

| N | Basic color |
|---|-------------|
| 0 | Black       |
| 1 | Red         |
| 2 | Green       |
| 3 | Yellow      |
| 4 | Blue        |
| 5 | Magenta     |
| 6 | Cyan        |
| 7 | White       |

`tuish_style` takes the same forms via `fg=`/`bg=` and folds colors and
attributes into a single SGR sequence.

### Composing Styles

Attributes and colors are cumulative. Combine them freely:

```sh
tuish_bold
tuish_fg 1
tuish_print "bold red text"
tuish_sgr_reset

tuish_dim
tuish_fg 242
tuish_print "dim gray"
tuish_sgr_reset

tuish_reverse
tuish_fg 4
tuish_bg 7
tuish_print " status bar "
tuish_sgr_reset
```

Always call `tuish_sgr_reset` after styled output to avoid leaking styles
into subsequent text.

### Raw SGR Access

For any SGR code not covered by a convenience function:

```sh
tuish_sgr '4;58;2;255;100;0'    # colored underline (if supported)
```
