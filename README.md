<!--
SPDX-FileCopyrightText: 2026 Alexandre Gomes Gaigalas <alganet@gmail.com>

SPDX-License-Identifier: ISC
-->

# tui.sh

TUI toolkit written in pure portable shell script. No compilation, no subprocesses, requires only `stty` (almost universal).

![Demo](https://i.imgur.com/t8NZbSe.gif)

## Quick Start

```sh
#!/bin/sh
_tuish_src_dir=./src
. "$_tuish_src_dir/compat.sh"
tuish_need term hid keybind

tuish_bind 'ctrl-w' 'tuish_quit'
tuish_bind 'idle'   '_render'

_render () {
    tuish_vmove 1 1
    tuish_print "Hello from tui.sh -- press Ctrl+W to quit"
}

tuish_start
```

## Features

- **Keyboard and mouse events** with named dispatch (`ctrl-w`, `char a`,
  `lclik`, `resize`, `idle`). VT and kitty keyboard protocols.
- **Declarative key bindings** -- `tuish_bind EVENT ACTION`, no
  boilerplate event handler needed.
- **Drawing primitives** -- cursor movement, 256/truecolor, text
  attributes, box drawing with four line styles and mixed-style junctions.
- **Viewport modes** -- fullscreen (alternate screen), fixed (inline
  region), and grow (streaming output).
- **Redraw scheduling** -- `requestAnimationFrame`-style coalescing so
  held keys don't cause lag.
- **Unicode-aware** -- display width calculation for CJK, emoji, combining
  marks. Box drawing auto-detects UTF-8 for Unicode line characters.
- **App-in-app hosting** -- run a whole tuish app inside a region of
  another, in one process with no forks. Either modally (the child takes
  the keyboard until it quits) or **cooperatively**: one event loop driving
  several live children at once, each ticking at its own negotiated rate,
  clipped to a scrolling pane, with focus and browser-style scroll chaining.
  `host.sh` does the bookkeeping. See [hosting.md](docs/hosting.md).

## Supported Shells

| Shell      | Version  |
|------------|----------|
| bash       | 4+       |
| zsh        | 5+       |
| ksh93      | AJM 93u+ |
| mksh       | R59+     |
| busybox sh | 1.30+    |

## Modules

Source `compat.sh` first, then load what you need. Each module pulls its own
dependencies with `tuish_need`, so naming a top-level module is enough.
Everything beyond the base is optional:

| Module        | Purpose                                         |
|---------------|-------------------------------------------------|
| `compat.sh`   | Shell normalization, portable output, terminal mode |
| `ord.sh`      | ASCII lookup tables                             |
| `tui.sh`      | Terminal lifecycle, traps, buffering, contexts  |
| `term.sh`     | Cursor, text placement, clearing, scroll regions |
| `sgr.sh`      | SGR color and text-attribute primitives         |
| `event.sh`    | Event loop, redraw scheduling                   |
| `hid.sh`      | Keyboard/mouse event name resolution            |
| `viewport.sh` | Fullscreen, fixed, and grow viewport modes      |
| `canvas.sh`   | Clipped sub-region with local coordinates       |
| `str.sh`      | String operations, Unicode display width        |
| `buf.sh`      | Indexed line buffer                             |
| `keybind.sh`  | Declarative event-to-action dispatch            |
| `clip.sh`     | System clipboard (OSC 52)                       |
| `draw.sh`     | Box drawing with styles and junctions           |
| `box.sh`      | Line-based boxes as printable strings           |
| `palette.sh`  | Semantic color roles, re-themable               |
| `prompt.sh`   | Line prompts: choice, yes/no, text, path        |
| `form.sh`     | Line forms: sections, questions, status rows    |
| `progress.sh` | Line progress: repaint line, append block       |
| `hl.sh`       | Generic code highlighting (standalone)          |
| `md.sh`       | Markdown to a record stream (standalone)        |
| `host.sh`     | Hosting several live apps in one loop           |
| `raw.sh`      | Opt-in raw input (line / single-key / full)     |

Entry scripts that do not run from the source directory should locate the modules
once, set `_tuish_src_dir`, and let `tuish_need` resolve the rest. An app that
keeps its own modules outside the toolkit tree also sets `_tuish_mod_path` to
the toolkit directory:

```sh
_dir="$(cd "$(dirname "$0")" && pwd)"
_tuish_src_dir="${_dir}/../src"
. "${_tuish_src_dir}/compat.sh"
tuish_need term hid keybind
```

`tuish_need` checks each module's load guard first and sources only what is
missing, looking in `_tuish_src_dir` then the colon-separated
`_tuish_mod_path` (the first match wins; a later copy is reported as shadowed).
With both unset it is a no-op for unloaded modules: that is **manual mode**,
where the caller's own source order is the contract, exactly as before automatic
dependencies. A hosted app skips this entire preamble: its host has already
sourced the toolkit.

`raw.sh` is the one opt-in module. Nothing pulls it incidentally; source it (or
name it only from a module that is itself raw-input functionality) when you need
single-keystroke input.

## Examples

```sh
bash examples/cooperative.sh  # One loop, two live apps: a clock + the editor
bash examples/editor.sh       # CUA-like text editor
bash examples/game.sh         # Emoji platformer (dirty-sprite renderer)
bash examples/boxes.sh        # Box drawing styles and composable layouts
bash examples/canvas_demo.sh  # Two independently scrollable clipped panels
bash examples/debug.sh        # Live event inspector
bash examples/width.sh        # Unicode width ACID test
bash examples/slow_menu.sh    # Streaming output in a grow viewport
sh examples/sgr-demo.sh       # SGR attributes and colors
sh examples/line-demo.sh      # Line layer: boxes, palette, prompts (feed an answer)
sh examples/form-demo.sh      # Line form: section, question, prompt
sh examples/progress-demo.sh  # Line progress: repaint line and append block
```

Each is **dual-mode**: run it standalone, or source it from another tuish app
and run it inside a region -- that is what `cooperative.sh` does with the
editor, and what the website does with all of them.

## Documentation

- [Getting Started](docs/getting-started.md) -- examples, architecture, module system
- [Core (tui.sh)](docs/tui.md) -- lifecycle, buffering, terminal variables
- [Terminal Mode (tty.sh)](docs/tty.md) -- raw-mode primitives and probes, shared by tui and raw
- [Terminal Output (term.sh)](docs/term.md) -- cursor, text placement, clearing, scrolling
- [SGR Color and Style (sgr.sh)](docs/sgr.md) -- colors and text attributes
- [Event Loop (event.sh)](docs/event.md) -- event lifecycle, redraw scheduling
- [HID (hid.sh)](docs/hid.md) -- complete event name reference
- [Viewport Modes (viewport.sh)](docs/viewport.md) -- fullscreen, fixed, grow
- [Hosting and Contexts](docs/hosting.md) -- one app inside another, cooperative multi-app loops
- [Box Drawing (draw.sh)](docs/draw.md) -- styles, junctions, clipping
- [Boxes (box.sh)](docs/box.md) -- printable line boxes, styles, ASCII backend
- [Palette (palette.sh)](docs/palette.md) -- semantic roles, re-theming
- [Prompts (prompt.sh)](docs/prompt.md) -- choice, yes/no, text, path, backends
- [Forms (form.sh)](docs/form.md) -- sections, questions, status rows
- [Progress (progress.sh)](docs/progress.md) -- repaint line, append block
- [Bundling](docs/bundling.md) -- inlining modules into one app file
- [String Utilities (str.sh)](docs/str.md) -- Unicode width, substrings
- [Line Buffer (buf.sh)](docs/buf.md) -- indexed line storage
- [Key Bindings (keybind.sh)](docs/keybind.md) -- declarative event dispatch
- [System Clipboard (clip.sh)](docs/clip.md) -- OSC 52 copy, and how paste works
- [Code Highlighting (hl.sh)](docs/hl.md) -- one generic lexer, token styles, fence modes
- [Markdown (md.sh)](docs/md.md) -- the record stream, the sink, the supported subset
- [Shell Compatibility](docs/compatibility.md) -- supported shells, limits, workarounds

## Releases

`scripts/release.sh --tag TAG` builds the `main` and `line-based` source
tarballs deterministically. `main` is the only source branch: the line-based
package is generated from it by `scripts/line-based.sh`, not maintained as a
branch (see `packaging/line-based/README.md`).

## License

ISC
