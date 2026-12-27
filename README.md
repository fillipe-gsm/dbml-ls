# dbml-ls

A [Database Markup Language (DBML)](https://dbml.dbdiagram.io/home) language server written in Lua 5.4.

It is editor-agnostic and speaks the Language Server Protocol over stdin/stdout, so Neovim, VS Code, or any other LSP client can use it without an HTTP server or a socket.

> [!WARNING]
> This is still in open alpha. Install it from a checkout with LuaRocks as shown below until it is published on LuaRocks.

## Requirements

- Lua 5.4+
- [LuaRocks](https://luarocks.org/) for installation

## Installation

Install from LuaRocks (once published):

```sh
luarocks install dbml-ls
```

Or install directly from a checkout:

```sh
luarocks make
```

This installs the `dbml-ls` executable into your LuaRocks tree. Add
`--local` to install into your user tree without root; in that case make
sure your shell has the user tree's paths, for example with
`eval "$(luarocks path)"`.

## Running

With `dbml-ls` installed, run it directly (LSP clients should use this as
their `cmd`):

```sh
dbml-ls
```

From a checkout without installing, from the project root, run:

```sh
lua src/main.lua
```

## Editors configuration

### Neovim

Neovim does not know the `dbml` filetype by default, so register it and start the server for that filetype:

```lua
vim.filetype.add({ extension = { dbml = "dbml" } })

vim.api.nvim_create_autocmd("FileType", {
  pattern = "dbml",
  callback = function(args)
    vim.lsp.start({
      name = "dbml-ls",
      cmd = { "dbml-ls" },
      root_dir = vim.fs.dirname(vim.api.nvim_buf_get_name(args.buf)),
    })
  end,
})
```

If you use a completion plugin such as `nvim-cmp` or the built-in `vim.lsp.completion`, it will consume the server's completion items.


## Status

Implemented:

- **Completion** for top-level keywords (`Table`, `Enum`, `Ref`,
  `TableGroup`, `Project`), common SQL/DBML types, user-defined enum
  types, column settings, table/enum names, columns after `table.` /
  alias member access, enum values, ref operators, and inline refs.
- **Hover** for tables, columns, types/enums, refs, indexes, table groups,
  and projects.
- **Document symbols** for tables, columns, enums, enum values, refs,
  table groups, and projects.
- **Go-to-definition** for tables, columns, aliases, enum types, enum
  values, ref endpoints, inline refs, composite ref columns, index
  columns, table group members, and table partial includes.
- **Rename** for tables, aliases, columns, enums, enum values, table
  partials, table groups, and projects, including refs, inline refs,
  composite refs, indexes, group members, partial includes, enum type
  usages, and enum defaults.
- **Find references** for the same symbols, with optional declaration
  inclusion.
- **Formatting** for the whole document, preserving comments, strings,
  backtick expressions, and index expressions.
- **Diagnostics** for syntax errors, duplicate definitions, unknown index
  columns, unresolved refs, unknown table group members, and unknown
  table partial includes.
- Full-text document synchronization, with defensive support for
  incremental changes.
- UTF-8 and UTF-16 position encoding negotiation.
- Snippet completion when the client supports it.
- A structured `dbml.Endpoint` / `dbml.Reference` model shared by refs,
  diagnostics, hover, definition, and rename.

The parser also understands quoted multi-word and schema-qualified types,
schema-qualified enums, index expressions, `checks` and `records` blocks,
composite references, and optional `?` relationship markers, so valid
modern DBML does not produce false syntax errors.

Not implemented yet:

- Range formatting (full-document formatting is supported)
- Workspace/multi-file indexing (single-buffer only for now)
- Syntax highlighting (belongs in a Neovim syntax or tree-sitter
  plugin, not in the language server)
- Semantic tokens


## Notes and limitations

- **Single file only.** The server parses the buffer sent by the client;
  it does not scan the workspace for other `.dbml` files. Cross-file refs
  and workspace-wide completion are not supported, which is why
  unresolved refs are diagnostics warnings rather than errors.
- **Table partials are not merged.** `~base` includes are recorded and
  validated, but inherited columns are not added to the including table.
  Diagnostics therefore skip column-resolution checks for tables with
  partial includes.
- DBML column types are free-form. The type list in completion is a set
  of suggestions, not a validation list.
- Index expressions, `checks` contents, and `records` sample data are
  parsed/skipped but not semantically validated yet.
- The parser is deliberately error-tolerant so completion keeps working
  while a statement is half-typed.
- Logs go to stderr only; stdout is reserved for the protocol.

## Development Details

### Diagnostics

Diagnostics are pushed on `textDocument/didOpen` and `didChange`, and
cleared on `didClose`. They use `source = "dbml-ls"` with stable codes.

**Errors** (1):

- Syntax errors from the lexer/parser (unclosed blocks, missing types,
  malformed refs, unterminated strings/comments, …)
- Duplicate tables, table partials, enums, columns, enum values, aliases,
  and named refs
- Unknown columns in an `indexes` block

**Warnings** (2):

- Unresolved tables or columns in top-level and inline refs
- Unknown `TableGroup` members
- Unknown `TablePartial` includes

Warnings are intentional for unresolved refs: the server is single-file,
so the target may be defined in another file. Type names are not
validated because DBML column types are free-form.

Tables that include a `TablePartial` (`~base`) inherit columns that the
parser does not merge yet; unresolved-column checks are skipped for those
tables to avoid false positives. Explicit duplicate columns are still
reported.

### Go to definition

`textDocument/definition` resolves the symbol under the cursor within the
current buffer:

- table names, aliases, and `TablePartial` declarations
- column declarations and usages
- enum names and enum values
- column types that name an enum (including schema-qualified enums)
- top-level ref endpoints and inline `[ref: ...]` targets
- individual columns in composite refs like `a.(x, y) > b.(x, y)`
- index columns and table group members
- table partial includes (`~base`)

Definitions return the declaration's name range, so the jump highlights
the useful token rather than the whole block. Cross-file definitions are
not supported; unresolved targets return `null`, matching the single-file
scope.

Resolving an enum value used in a `default:` string (for example
`default: 'barbell'` on an `exercise_category` column) is not implemented
yet; it is a natural follow-up.

### Rename

`textDocument/prepareRename` and `textDocument/rename` are implemented
for the current buffer. Renaming a symbol updates its declaration and
the references the server knows about:

- table names, including refs, inline refs, composite refs, group
  members, and `TablePartial` includes
- table aliases and their refs/group members
- column names, including refs, inline refs, composite refs, and indexes
- enum names and schema-qualified/bare type usages
- enum values and matching `default: 'value'` strings
- table groups and projects (declaration only)

`prepareRename` refuses positions that are not actual symbol names, such
as table/column settings or a ref operator.

Names that need it are double-quoted automatically (spaces, reserved
words, special characters). Renames that would collide with an existing
symbol in the same scope are rejected. Records sample data and
expression indexes are not updated yet, and cross-file rename remains
out of scope.

In Neovim, the existing `grn` mapping (`vim.lsp.buf.rename`) already uses
this; no config change is needed.

### Find references

`textDocument/references` returns every occurrence the server knows
about in the current buffer, respecting the client's
`includeDeclaration` flag. Rename and find-references share the same
occurrence traversal, so they cannot disagree about what counts as a
reference.

References cover the same targets as rename: tables, aliases, columns,
enums, enum values, table partials, table groups, and projects. That
includes top-level refs, inline refs, composite refs, indexes, group
members, partial includes, enum type usages, and enum-value defaults.

Positions that are not actual symbol names (settings, ref operators, and
so on) return an empty list. Cross-file references remain out of scope.

In Neovim, `grr` is mapped to `vim.lsp.buf.references()` when the server
attaches.

### Formatting

`textDocument/formatting` formats the whole document. The formatter is
token-preserving: it only changes whitespace and never drops or rewrites
comments, strings, backtick expressions, quoting, casing, ordering, or
index expressions.

Style:

- two-space indentation (or the client's `tabSize` / `insertSpaces`)
- one blank line between top-level blocks; consecutive `Ref` lines stay
  grouped
- one entry per line for columns, enum values, index entries, group
  members, and project settings
- one space around ref operators, with optional markers kept intact
  (`>?`, `?>`, `?<`, `<?`, `<>`)
- settings use `[pk, not null]` style; `key: value`; commas followed by a
  space
- exactly one trailing newline

Formatting is refused when the document has syntax errors, so the
server never turns a broken file into a differently-broken file.

In Neovim, `<leader>f` already routes through conform and falls back to
the LSP formatter. Format-on-save currently enables only Lua, Python,
Rust, and Bash; add `dbml = true` to `enabled_filetypes` in
`lua/plugins/_conform.lua` if you want DBML formatted on save.

### Requirements

- Lua 5.4
- [LuaRocks](https://luarocks.org/) for installing/packaging the project;
  `luarocks make` uses the checked-in rockspec.
- [Lux](https://github.com/lumen-oss/lux) only if you want to use
  `lx test` / `lx run`. Running the server directly with `lua` needs no
  dependencies.

### Running

From a checkout, either install the `dbml-ls` executable with
`luarocks make` and run `dbml-ls`, or run from the project root:

```sh
lua src/main.lua
```

The server reads LSP messages from stdin and writes them to stdout.
Nothing else is written to stdout. Set `DBML_LS_LOG=1` to log to stderr:

```sh
DBML_LS_LOG=1 dbml-ls
DBML_LS_LOG=1 lua src/main.lua
```

> **Do not use `lx run` as the LSP `cmd`.** Lux writes a newline to
> stdout before the process starts, which corrupts the protocol stream.
> `lx run` is fine for manual poking (the server tolerates leading blank
> lines), but clients should launch `dbml-ls` (or `lua src/main.lua` in a
> checkout) directly.


### Testing

```sh
lx test
```

Lux installs `busted` as a test dependency. If you already have `busted`
on your `PATH`, you can run it directly from the project root; `.busted`
sets up the `src/` module path.

The suite covers the JSON wrapper, lexer, parser, the `Endpoint` /
`Reference` model, document/position mapping, completion, hover,
go-to-definition, rename, find-references, formatting, document symbols,
diagnostics, RPC framing, server lifecycle, and a full stdio integration
test of `src/main.lua`.

Source modules carry LuaCATS annotations for their public methods,
internal helpers, AST nodes, and LSP payloads. `src/dbml/types.lua` holds
the shared class definitions, so LuaLS provides parameter names, return
types, and field completion while reviewing the code.
