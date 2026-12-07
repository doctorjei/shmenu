<!--
SPDX-FileCopyrightText: 2026 Alexandre Gomes Gaigalas <alganet@gmail.com>

SPDX-License-Identifier: ISC
-->

# shmenu

A line-based UI toolkit in portable shell script. It builds menus, prompts,
forms, boxes and progress bars as **printable output**: no cursor positioning,
no alternate screen, no raw mode, no stty. A run can be piped, captured, diffed
and replayed, which is what an installer wants.

shmenu is a line-based fork of [tui.sh](https://github.com/alganet/tuish);
the line layer is the part this fork carries.

## Quick Start

```sh
#!/bin/sh
_tuish_src_dir=./src
. "$_tuish_src_dir/compat.sh"
tuish_need form

tuish_section 'Network' intro
tuish_sub 'How should the box reach the network?'

tuish_question_begin 'Choose a mode' 'bph' ': ' 1
tuish_question_item b 'Bridge' 'share the host network'
tuish_question_item p 'Ports'  'publish selected ports'
tuish_question_item h 'Host-only' 'no external access'
tuish_question_ask

case "$TUISH_PROMPT_CHOICE" in
	b) mode=bridge ;;
	p) mode=ports ;;
	h) mode=host ;;
esac
```

Feed an answer on stdin to run it non-interactively:

```sh
printf 'p\n' | sh example.sh
```

## Features

- **Line prompts** — choice, yes/no, free text and paths. On bash with a
  terminal the readline backend gives arrows, history and TAB (TAB fills a
  choice's default and completes paths); every other shell and every captured
  run uses the plain line backend.
- **Forms** — sections, subtitles, explainers, banners, status rows, inline
  name lists and the register-then-run question builder.
- **Boxes** — four styles × Unicode/ASCII, built as strings so they are
  capturable and reusable.
- **Semantic palette** — general roles (`error`, `success`, `muted`, …) over
  plain SGR, re-themable at runtime, with a deterministic on/off switch.
- **Progress** — a repaint line for terminals and an append-only block for
  pipes, in marks or dots mode.
- **Unicode-aware width** — CJK, emoji and combining marks are measured in
  display columns, not bytes.
- **Packaging** — bundle an app and its module closure into one file, then
  shrink it with the level packer.

## Supported Shells

| Shell      | Version  |
|------------|----------|
| dash       | 0.5+     |
| bash       | 4+       |
| zsh        | 5+       |
| ksh93      | AJM 93u+ |
| mksh       | R59+     |
| busybox sh | 1.30+    |

The readline prompt backend is bash-only; other shells use the line backend.

## Modules

Source `compat.sh` first, then load what you need. Each module pulls its own
dependencies with `tuish_need`, so naming a top-level module is enough.

| Module        | Purpose                                         |
|---------------|-------------------------------------------------|
| `compat.sh`   | Shell normalization, output primitive, loader, probes |
| `ord.sh`      | ASCII lookup tables and the box glyph catalog    |
| `str.sh`      | String operations, Unicode display width        |
| `palette.sh`  | Semantic color roles, re-themable (standalone)  |
| `box.sh`      | Line-based boxes as printable strings           |
| `prompt.sh`   | Line prompts: choice, yes/no, text, path        |
| `form.sh`     | Line forms: sections, questions, status rows    |
| `progress.sh` | Line progress: repaint line, append block       |

Dependencies: `form → box prompt palette`; `box → ord str`; `prompt → palette`;
`str → ord`; `progress → str`.

Entry scripts that do not run from the source directory should locate the modules
once, set `_tuish_src_dir`, and let `tuish_need` resolve the rest. An app that
keeps its own modules outside the toolkit tree also sets `_tuish_mod_path` to
the toolkit directory:

```sh
_dir="$(cd "$(dirname "$0")" && pwd)"
_tuish_src_dir="${_dir}/../src"
. "${_tuish_src_dir}/compat.sh"
tuish_need form
```

`tuish_need` checks each module's load guard first and sources only what is
missing, looking in `_tuish_src_dir` then the colon-separated
`_tuish_mod_path` (the first match wins; a later copy is reported as shadowed).
With both unset it is a no-op for unloaded modules: that is **manual mode**,
where the caller's own source order is the contract.

## Examples

```sh
sh examples/line-demo.sh      # Boxes, palette roles and the ASCII backend
sh examples/form-demo.sh      # Section, question, prompt (feed an answer)
sh examples/progress-demo.sh  # Repaint line and append block
```

All three are deterministic output; none touches a tty.

## Documentation

- [Getting Started](docs/getting-started.md) -- the line layer, the loader, and an app
- [Shell Compatibility](docs/compatibility.md) -- supported shells, limits, workarounds
- [Compatibility Layer (compat.sh)](docs/compat.md) -- shell normalization, probes, `tuish_need`
- [ASCII Tables (ord.sh)](docs/ord.md) -- lookup tables and the glyph catalog
- [String Utilities (str.sh)](docs/str.md) -- Unicode width, substrings, padding
- [Palette (palette.sh)](docs/palette.md) -- semantic roles, re-theming
- [Prompts (prompt.sh)](docs/prompt.md) -- choice, yes/no, text, path, backends
- [Forms (form.sh)](docs/form.md) -- sections, questions, status rows
- [Progress (progress.sh)](docs/progress.md) -- repaint line, append block
- [Bundling](docs/bundling.md) -- inlining modules into one app file, and packing

## License

ISC
