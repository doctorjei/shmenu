<!--
SPDX-FileCopyrightText: 2026 Jei Blanchard <jjb@eng.ufl.edu>

SPDX-License-Identifier: ISC
-->

# Prompt Layer (prompt.sh)

Line-based prompts: a choice cluster, a yes/no question, a three-way prose
question, and free-text / path input. Reads one line from stdin, so a piped
answer works and a run can be captured or diffed.

Source it through the loader:

```sh
_tuish_src_dir=./src
. "$_tuish_src_dir/compat.sh"
tuish_need prompt
```

`prompt` pulls `palette`. Output is plain text when color is off.

## The primitive

```sh
tuish_prompt PROMPT OPTIONS [SUFFIX] [DEFAULT_ENTRY] [LOOPED] [INVALID_MSG]
```

| Argument | Meaning |
|---|---|
| `PROMPT` | Question text, bare: no trailing `?`, `:`, or other suffix punctuation. |
| `OPTIONS` | Option keys in display order. Two grammars, below. |
| `SUFFIX` | Text after the cluster. Default `': '`; yes/no prompts pass `'? '`. |
| `DEFAULT_ENTRY` | 0-based index into the options. `-1` = no default. Default `0`. |
| `LOOPED` | `1` (default) re-asks until valid; `0` returns after one read. |
| `INVALID_MSG` | Printed to stderr on invalid input. Empty disables it. |

Two option grammars:

- **Key run** — one character per option, e.g. `'ync'` renders `[y/N/c]`.
- **Labeled** — whitespace-separated `KEY:LABEL` tokens, e.g.
  `'y:es n:o c:ase-by-case'` renders `[y]es, [N]o, or [c]ase-by-case`. Each
  option is its own bracket; separators are `, ` and `, or ` before the last.

The default's letter is capitalised and both its letter and label take the
`accent` role; other options are `muted`; brackets and separators are `muted`.
Labels are display only — the answer is always the key. A labeled prompt
accepts any case-insensitive prefix of the displayed word, so `y`, `yes`, `n`,
`no`, `c`, `case`, and `case-by-case` all work.

Rendering, with the default indent of two spaces:

```
  Which option [a/B/c]: 
  Proceed [Y/n]? 
  Start servers: [y]es, [N]o, or [c]ase-by-case? 
```

## Results

| Variable | Value |
|---|---|
| `TUISH_PROMPT_RESULT` | `choice`, `quit`, `invalid`, `eof`, or `text` (text prompts). |
| `TUISH_PROMPT_CHOICE` | The chosen key, lowercased, for `choice`. |
| `TUISH_PROMPT_BOOL` | `1`/`0` for `tuish_ask_yn`; empty on quit/eof. |
| `TUISH_PROMPT_TEXT` | The answer for text/path prompts. |

Return status is 0 for `choice`/`quit`/`text`, 1 for `invalid`/`eof`. A
non-looping call (`LOOPED=0`) must be used in a guard, because the shell's
`set -e` would otherwise react to the `invalid` status.

`quit` is matched before the options, so it wins if a token overlaps one. The
tokens come from `TUISH_PROMPT_QUIT` (default `'q quit'`, case-insensitive,
space-separated; empty disables quitting).

## Conveniences

All loop until valid and share the primitive's results.

```sh
tuish_ask_choice PROMPT OPTIONS [DEFAULT_ENTRY=0]
tuish_ask_yn     PROMPT [DEFAULT_ENTRY=0]
tuish_ask_ync    PROMPT [DEFAULT_ENTRY=0]
tuish_ask_text   PROMPT [DEFAULT]
tuish_ask_path   PROMPT [DEFAULT]
```

`tuish_ask_ync` is the three-way prose prompt; `DEFAULT_ENTRY` indexes `y` (0),
`n` (1), `c` (2), and the result is `y`, `n`, or `c` in `TUISH_PROMPT_CHOICE`.

`tuish_ask_text` takes the default as the answer on an empty line and shows it
in brackets; with no default, an empty answer is a valid empty result.
`tuish_ask_path` has the same contract and flags the call as a filesystem path
for a completion-capable backend (the line backend cannot complete and reads
the line unchanged).

## Configuration

| Variable | Meaning |
|---|---|
| `TUISH_PROMPT_INDENT` | Leading indent, default two spaces; empty removes it. |
| `TUISH_PROMPT_QUIT` | Quit tokens (space-separated, case-insensitive). |
| `TUISH_PROMPT_COMPLETE` | `path` or empty; a hint for a completion backend. |

The form layer's `tuish_question_ask` uses this layer for its prompt, so the
same `OPTIONS` grammar and results apply there.
