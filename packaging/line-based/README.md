# Line-based package sources

`main` is the only source branch. The line-based package is **generated** from
it by `scripts/line-based.sh`; nothing here ships in the package itself (the
generator deletes this whole directory after reading it).

- `exclude.txt` — paths in `main` that the package does not carry. Supports
  globs and `!` re-includes.
- `overlay/` — replacement files copied over the package tree. These are the
  product-facing documents that differ from `main`'s full-tree versions:
  `README.md`, `docs/getting-started.md`, `docs/compatibility.md`.

Everything else is shared with `main`. Where a shared file needs a
full-screen-only block for `main` readers, it is marked:

```sh
# #@full-only
...full-tree content...
# #@full-only-end
```

```markdown
<!-- #@full-only -->
full-tree prose
<!-- #@full-only-end -->
```

The generator drops the block and its marker lines from the package; `main`
keeps the block. Shared wording must be true on both trees, so there is no
line-only marker.

The package README's documentation list lives between `#@docs-index` and
`#@docs-index-end`; the generator regenerates it from the shipped `docs/*.md`
headings.

`tests/unit/test_line_based.sh` checks the package shape, overlay, marker
stripping, generated index, and determinism. Run it, and
`scripts/release.sh --tag … --out …`, after changing anything here.
