# Why dune uses `_build` instead of `build`

## Origin: OCamlbuild

The `_build` convention did not start with dune. It was established by
**OCamlbuild**, the build system that dominated the OCaml ecosystem before dune
(then called jbuilder) replaced it. The OCamlbuild manual states:

> "OCamlbuild does all its work in a single `_build` directory, to help keep
> your source code directory tree clean."
>
> "It is **by convention** the subdirectory `_build` of the root directory,
> although this can be set with the `-build-dir` command-line option."

The manual treats the name as a convention without providing an explicit
rationale for the underscore prefix specifically.

## Dune inherited the convention

Dune (originally called jbuilder, first committed in October 2016) was
designed as a direct replacement for OCamlbuild in the OCaml ecosystem.
Keeping the same build directory name eased migration and maintained
familiarity for existing OCaml developers. No commit or design document in the
dune repository records the decision explicitly — the name was simply carried
over.

## The underscore prefix as an ecosystem pattern

The underscore prefix is consistent with how several co-existing OCaml/Unix
tools mark directories they own and manage:

| Directory | Tool |
|-----------|------|
| `_build`  | dune / ocamlbuild |
| `_opam`   | opam (local switches) |
| `_esy`    | esy (package manager) |
| `_darcs`  | Darcs (version control) |

Dune itself treats all of these as special: in `src/dune_rules/pkg_rules.ml`
they are explicitly listed as directories to skip when traversing the source
tree:

```ocaml
| ".hg" | ".git" | "_darcs" | "_opam" | "_build" | "_esy" -> true
```

The underscore prefix conveys "managed by a tool, not part of the project
source" — analogous to the dot-prefix convention (`.git`, `.hg`) used by
version control systems for their metadata directories.

## The name is configurable

Despite the strong convention, `_build` is not hardcoded as an immutable
choice. Dune exposes it as a runtime option. From `bin/common.ml`:

```ocaml
let default_build_dir = "_build"
```

It can be overridden with:

```bash
dune build --build-dir build    # command-line flag
DUNE_BUILD_DIR=build dune build # environment variable
```

This means a project that wants clangd's `build/` lookup to work out of the
box can simply set `DUNE_BUILD_DIR=build`.

## Relation to clangd

clangd looks for `compile_commands.json` (used by C/C++ projects) in parent
directories and in subdirectories named `build/`, but not `_build/`. For
purely OCaml projects this is largely irrelevant since dune does not generate
`compile_commands.json`. The analogous concern for OCaml is ocamllsp's merlin
configuration (see `study.md`), which is found by the `dune ocaml-merlin`
server rather than by a directory walk, so the `_build` name does not affect
ocamllsp's ability to find its configuration.
