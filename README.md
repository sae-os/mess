# MESS

Multi-repository Environment Synchronization System

MESS describes a workspace of independent Git repositories. Git handles
branches, commits, forks and pushes. Version 0.1.0 reads manifests offline.
It does not clone repositories, create workspaces, resolve refs or write locks.

## Try it

From the repository root on Linux, run either command with Nix.

```sh
nix run -- validate --manifest examples/manifest.sexp
nix run -- list --manifest examples/manifest.sexp
```

Both commands default to `manifest.sexp` in the current directory.
Use `mess --help`, `mess list --help`, `mess validate --help` or
`mess --version` after installing the binary.

Validation checks declarations and relationships. A successful check makes
no claim about the existence of a remote or revision. Listing preserves
declaration order, including children declared before parents.

Exit codes are 0 on success, 2 for usage or manifest errors and 4 for
file errors. Diagnostics go to stderr. See the [format guide](docs/manifest.md)
and [example workspace](examples/manifest.sexp).

## Develop

```sh
nix develop
make
make test
make check
make run ARGS="list --manifest examples/manifest.sexp"
```

The flake supplies OCaml, Dune, GNU Make, OCamlFormat and REUSE for
x86-64 and AArch64 Linux. With equivalent native tools, skip the shell.
The test suite uses Bash and standard Unix comparison tools.

| Target | Action |
| --- | --- |
| `make` or `make build` | Compile with Dune |
| `make run ARGS="..."` | Run the local executable |
| `make test` | Run Dune tests and CLI comparisons |
| `make fmt` | Apply formatting |
| `make fmt-check` | Check formatting |
| `make lint` | Check REUSE licensing |
| `make check` | Build and run all local checks |
| `make clean` | Clean Dune artifacts |
| `make help` | List targets |

Run `nix flake check` to test the packaged build and source quality in
Nix. Run `nix build` to produce `result/bin/mess`.

Licensed under [AGPL-3.0-only](LICENSE).
