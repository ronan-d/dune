# How dune generates ocamllsp configuration

When ocamllsp starts on a fresh project, it prompts you to run `dune build`
first. This is because dune generates Merlin configuration files during the
build, which ocamllsp reads to provide completions, type hints, go-to-definition,
etc.

## Configuration format and location

Dune writes binary configuration files into
`_build/<context>/<stanza-dir>/.merlin-conf/`.

A **context** is a named build environment defined in the workspace file. Its
name becomes a directory under `_build/`. The default context is simply called
`default` (`Context_name.default = "default"` in
`src/dune_engine/context_name.ml`). Additional contexts (e.g. for
cross-compilation or alternative compiler switches) get their own sibling
directories such as `_build/4.14/` or `_build/cross/`.

The `.merlin-conf/` directory is placed **next to the stanza's build
artifacts**, mirroring the source tree layout. For example, a library or
executable defined in `bin/dune` produces
`_build/default/bin/.merlin-conf/<id>`.

File naming (defined in `src/dune_rules/merlin/merlin_ident.ml`):
- Libraries: `.merlin-conf/lib-<lib_name>`
- Executables: `.merlin-conf/exe-<exe_name>` (hashed if multiple exes share a name)
- Melange targets: `.merlin-conf/melange-<target>`

The constant `merlin_folder_name = ".merlin-conf"` is defined in
`merlin_ident.ml`.

## Configuration content

Each file inside the `.merlin-conf/` directory (e.g. `lib-mylib` or `exe-main`)
is a binary file produced by OCaml's `Marshal` module, prefixed with a magic
string of the form `DUNE-<name>v<version>:` for forward-compatibility checking
(implemented in `src/dune_util/persistent.ml`). It encodes a `Processed.t`
value with:

**Global config** (shared across all modules in the stanza):
- stdlib directory
- source root
- object dirs (`B` directives) and source dirs (`S` directives)
- hidden dirs (`BH`, `SH`)
- compiler flags (`FLG`)
- file extensions (`SUFFIX`)
- index files (`INDEX`)
- module parameters

**Per-file config** (per module):
- `opens`: implicit opens for that module
- `module_`: the unit name (`UNIT_NAME`)
- `reader`: custom reader for non-standard file types (`READER`)

**Per-file pp config**:
- `-pp` and `-ppx` flags per module

When exported as text (e.g. for `dump-dot-merlin`), these become standard
Merlin directives: `B`, `S`, `BH`, `SH`, `FLG`, `STDLIB`, `SOURCE_ROOT`,
`EXCLUDE_QUERY_DIR`, `INDEX`, `UNIT_NAME`, `SUFFIX`, `READER`.

## Key source files

| File | Role |
|------|------|
| `src/dune_rules/merlin/merlin.ml` | Core generation logic (821 lines) |
| `src/dune_rules/merlin/merlin.mli` | Public interface |
| `src/dune_rules/merlin/merlin_ident.ml` | File naming and path helpers |
| `src/dune_rules/lib_rules.ml` | Calls `Merlin.make` for libraries (~line 629) |
| `src/dune_rules/exe_rules.ml` | Calls `Merlin.make` for executables (~line 334) |
| `src/dune_rules/melange/melange_rules.ml` | Calls `Merlin.make` for Melange (~line 493) |
| `src/dune_rules/gen_rules.ml` | Collects merlin configs, calls `Merlin.add_rules` |
| `bin/ocaml/ocaml_merlin.ml` | CLI commands consumed by ocamllsp |

## Generation trigger

In `merlin.ml`, `add_rules` calls `dot_merlin` only when the build context has
Merlin enabled:

```ocaml
let add_rules sctx ~dir ~more_src_dirs ~expander merlin =
  Memo.when_
    (Context.merlin (Super_context.context sctx))
    (fun () -> dot_merlin sctx ~more_src_dirs ~expander ~dir merlin)
```

`Context.merlin` returns `true` for the default build context and `false` for
cross-compilation contexts. This is why ocamllsp needs `dune build` to have
run — only then does dune emit the `.merlin-conf` files.

Each rule stanza (library, executable, Melange target) calls `Merlin.make` to
construct a config, then `gen_rules.ml` collects all of them and calls
`Merlin.add_rules` to register the build rules that write the binary files.

## How ocamllsp reads the configuration

`bin/ocaml/ocaml_merlin.ml` implements a server protocol over stdin/stdout
using csexp:

- **`dune ocaml-merlin start-session`**: starts a long-running server that
  ocamllsp communicates with. Input is `(File "<path>")` commands or `Halt`;
  output is merlin configuration s-expressions for the given file.
- Configuration discovery: walks up from the file's directory looking for
  a `.merlin-conf/` directory, which sits alongside the stanza's build
  artifacts (e.g. `_build/default/bin/.merlin-conf/`).

Debugging commands:
- **`dune ocaml merlin dump-config <path>`**: dumps the full config in
  human-readable form.
- **`dune ocaml dump-dot-merlin <path>`**: outputs the traditional `.merlin`
  text format.

## Workspace and context selection

`src/source/workspace.ml` defines a `merlin_context : Context_name.t option`
field that selects which build context's merlin files are served. This matters
when multiple contexts are configured (e.g. default + cross-compilation).

## Dialect support

`src/dune_lang/dialect.ml` allows a `merlin_reader` field for custom file
extensions (e.g. `.mlx` for Melange). This populates the `READER` directive
in the generated config, telling Merlin how to preprocess non-standard source
files before analysis.

## Summary flow

```
dune build
  └─ gen_rules.ml: iterate stanzas
       └─ lib_rules / exe_rules / melange_rules: Merlin.make → Merlin.t
            └─ Merlin.add_rules (if context has merlin enabled)
                 └─ dot_merlin: writes _build/<ctx>/<stanza-dir>/.merlin-conf/<id>

ocamllsp starts
  └─ dune ocaml-merlin start-session
       └─ receives (File "/path/to/foo.ml")
            └─ walks up to find _build/<ctx>/<stanza-dir>/.merlin-conf/
                 └─ reads binary config, sends s-exp response to ocamllsp
```
