# How clangd uses compile_commands.json

clangd is a C/C++ language server. To provide accurate completions, diagnostics,
and navigation, it needs to know the exact compiler flags used to build each
source file — include paths, preprocessor defines, language standard, etc. It
gets this information from a **compilation database**, most commonly a file
named `compile_commands.json`.

## The compilation database format

`compile_commands.json` is a JSON array where each element describes one
compilation step (one translation unit). The format is specified by the
[Clang JSON Compilation Database](https://clang.llvm.org/docs/JSONCompilationDatabase.html).

Mandatory fields per entry:

| Field | Description |
|-------|-------------|
| `file` | The source file being compiled (used as the lookup key) |
| `directory` | Working directory; relative paths in `command`/`arguments` are resolved against it |
| `arguments` or `command` | The full compiler invocation. `arguments` is a JSON array (preferred); `command` is a shell-escaped string |

Optional field:

| Field | Description |
|-------|-------------|
| `output` | The object file produced; disambiguates when the same source is compiled multiple ways |

The spec notes that `arguments` is preferred over `command` because shell
escaping/unescaping is a common source of errors.

Example entry:
```json
[
  {
    "directory": "/home/user/myproject/build",
    "file": "/home/user/myproject/src/foo.cpp",
    "arguments": ["clang++", "-std=c++17", "-I../include", "-DFOO=1", "-c", "foo.cpp"]
  }
]
```

## How clangd discovers the file

When clangd opens a source file, it walks up the directory tree from the file's
location looking for `compile_commands.json`, and also checks subdirectories
named `build/` at each level
([clangd installation docs](https://clangd.llvm.org/installation)).

For example, when editing `$SRC/gui/window.cpp`, clangd searches:
1. `$SRC/gui/compile_commands.json`
2. `$SRC/gui/build/compile_commands.json`
3. `$SRC/compile_commands.json`
4. `$SRC/build/compile_commands.json`
5. … and so on up the tree

This behaviour can be overridden with the `CompileFlags.CompilationDatabase`
setting in a `.clangd` config file, which accepts a directory path, `Ancestors`
(the default), or `None` to disable database lookup entirely
([clangd config docs](https://clangd.llvm.org/config)).

## How clangd uses the information

Once the database is found, clangd looks up the entry whose `file` field
matches the source file being edited and reconstructs the compiler invocation.
It then parses the file as Clang would, giving it accurate:

- include search paths (`-I`, `-isystem`, …)
- preprocessor defines (`-D`)
- language standard (`-std=c++17`, …)
- target triple and platform flags

The `.clangd` config file can augment or override these flags via
`CompileFlags.Add` and `CompileFlags.Remove` without modifying the database.

## How build systems generate the file

### CMake (most common)

Pass `-DCMAKE_EXPORT_COMPILE_COMMANDS=ON` (or `=1`) at configure time:

```bash
cmake -B build -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
cmake --build build
```

CMake writes `compile_commands.json` into the build directory. Because clangd
also checks `$SRC/build/`, placing the build directory there (or symlinking the
file to the source root) is enough for clangd to find it automatically
([CMake docs](https://cmake.org/cmake/help/latest/variable/CMAKE_EXPORT_COMPILE_COMMANDS.html)).

**Constraint:** only Makefile and Ninja generators support this variable; it is
ignored for Visual Studio, Xcode, and other IDE generators.

### Clang's `-MJ` flag

Clang itself can emit a compilation database fragment for a single file:

```bash
clang++ -MJ foo.o.json -c foo.cpp
```

Fragments from all files can then be concatenated (with a surrounding `[…]`)
into a full `compile_commands.json`.

### Bear (for Make-based builds)

[Bear](https://github.com/rizsotto/Bear) intercepts compiler calls by wrapping
the build command:

```bash
bear -- make        # Bear ≥ 3.0
bear make           # Bear 2.4.x
```

It produces `compile_commands.json` in the current directory by recording every
compiler invocation made during the build. Running `make clean` first ensures
all files are recompiled and captured.

### Bazel

The [bazel-compile-commands-extractor](https://github.com/hedronvision/bazel-compile-commands-extractor)
generates the file from Bazel's build graph.

### compiledb (Windows / nmake)

[compiledb](https://github.com/nickdiego/compiledb) serves a similar role to
Bear for Windows builds using nmake or similar tools.

## Fallback: compile_flags.txt

When no `compile_commands.json` is available, clangd accepts a simpler
`compile_flags.txt` file with one compiler flag per line, applied uniformly to
all files in the directory tree. This works for small projects but does not
support per-file flags and disables background indexing.
