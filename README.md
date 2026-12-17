# MESS

Multi-repository Environment Synchronization System

MESS describes a workspace of independent Git repositories. Git handles
branches, commits, forks and pushes. MESS initializes a distribution
checkout and discovers its manifest from any subdirectory. Projects are
listed and validated offline. Project synchronization, status reporting
and distribution lockfiles are deferred.

## Initialize a workspace

```sh
mess init https://example.org/saeos.git
cd saeos
mess validate
mess list
```

Replace the illustrative URL with a distribution containing a root
`manifest.sexp`. Use `mess init` without arguments inside an existing
clone. Only the distribution is cloned. See the [workspace guide](docs/workspace.md)
for destination rules, ownership checks and local paths.

## Try it

From the repository root on Linux, run either command with Nix.

```sh
nix run . -- validate --manifest examples/manifest.sexp
nix run . -- list --manifest examples/manifest.sexp
```

An explicit file takes precedence over the nearest workspace manifest.
Outside a workspace both commands default to `./manifest.sexp`.
Use `mess --help`, `mess list --help`, `mess validate --help` or
`mess --version` after installing the binary.

Validation checks declarations and relationships. A successful check makes
no claim about the existence of a remote or revision. Listing preserves
declaration order, including children declared before parents.

Exit codes are 0 for success, 2 for input or schema errors, 3 for conflicts,
4 for filesystem or Git failures and 5 for a busy initializer. Diagnostics go to stderr. See the [format guide](docs/manifest.md)
and [example workspace](examples/manifest.sexp).

## Develop

```sh
nix develop
make
make test
make check
make run ARGS="list --manifest examples/manifest.sexp"
```

The flake supplies OCaml, Dune, Git, GNU Make, OCamlFormat and REUSE for
x86-64 and AArch64 Linux. With equivalent native tools, skip the shell.
Linux builds require a C compiler and renameat2 support.
The test suite uses Bash and standard Unix comparison tools.

| Target | Action |
| --- | --- |
| `make` or `make build` | Compile with Dune |
| `make run ARGS="..."` | Run the local executable |
| `make test` | Run Dune tests and CLI comparisons |
| `make test-unit` | Run unit tests |
| `make test-integration` | Run disposable Git and CLI tests |
| `make fmt` | Apply formatting |
| `make fmt-check` | Check formatting |
| `make lint` | Check REUSE licensing |
| `make check` | Build and run all local checks |
| `make clean` | Clean Dune artifacts |
| `make help` | List targets |

Run `nix flake check` to test the packaged build and source quality in
Nix. Run `nix build` to produce `result/bin/mess`.

Licensed under [AGPL-3.0-only](LICENSE).
