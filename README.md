# MESS

Multi-repository Environment Synchronization System

MESS describes a workspace of independent Git repositories. Git handles
branches, commits, forks and pushes. MESS initializes a distribution
checkout and discovers its manifest from any subdirectory. Projects are
listed and validated offline. Maintainers can resolve revisions into a tracked
lockfile. Use `mess sync` to check out the pinned commits.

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

## Check out projects

With a distribution that ships a matching `manifest.lock`, run

```sh
mess sync --dry-run
mess sync
```

Sync shows live progress. Use `-v` for timed logs or `-q` for a summary.
Use `mess sync kernel libc` for selected projects and their ancestors.
Use `mess sync --profile NAME` for a [named selection](docs/manifest.md#checkout-profiles).
Without a selection, sync and status use the manifest default or all projects.
Start a Git branch before editing a detached checkout. See the
[sync guide](docs/sync.md) for local changes, offline use and recovery.

## Inspect local work

Use `mess status --profile full` to inspect every project offline or `mess status kernel`
to include the kernel and its required ancestors. For CI, use
`mess status --check --json`. See the [status guide](docs/status.md).

## Select source revisions

From an initialized distribution workspace, review changes before publishing.

```sh
mess update --dry-run
mess update
mess validate --locked
git diff -- manifest.lock
```

For the first lock, inspect the new untracked file directly. MESS never stages
it. A later `mess update kernel` refreshes only that project. See the
[lockfile guide](docs/lockfiles.md) for tag protection, recovery and JSON.

## Try it

From the repository root on Linux, run these commands with Nix.

```sh
nix run . -- validate --manifest examples/manifest.sexp
nix run . -- validate --locked --json --manifest examples/manifest.sexp
nix run . -- list --manifest examples/manifest.sexp
```

An explicit file takes precedence over the nearest workspace manifest.
Outside a workspace read-only commands default to `./manifest.sexp`.
Use `mess --help`, `mess list --help`, `mess validate --help` or
`mess --version` after installing the binary.

Validation checks declarations and relationships. A successful check makes
no claim about the existence of a remote or revision. Listing preserves
declaration order, including children declared before parents.

Exit codes are 0 for success, 1 for a stale or missing lock or failed status check, 2 for input or schema errors, 3 for conflicts,
4 for filesystem or Git failures and 5 for a busy writer. JSON mode includes errors on stdout. See the [format guide](docs/manifest.md)
and [example workspace](examples/manifest.sexp).

## Worker limits

Use `-j N` or `--jobs N` with status, sync and update. Status uses up to
eight workers by default and sync uses four. Update stays serial unless
you request parallel resolution. See [performance measurements](docs/performance.md)
for the local comparison commands and results.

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
The test suite uses Bash, Python 3 and standard Unix comparison tools.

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

See the [validation guide and audit](docs/audit.md) for recovery, concurrency,
fuzz and stress testing. The [benchmarks](docs/benchmarks.md) include
local measurements and reproduction commands. Run `make bench` locally.
GitHub Actions only runs correctness tests and build checks.

Licensed under [AGPL-3.0-only](LICENSE).

### Integration checkouts

Check for both flags in `mess init --help`. For an isolated test of a nested
project from a fork, supply a file like this (replace the illustrative pin).

```scheme
(overrides (format 1)
  (project "child" (remote "ssh://test@host/u")
    (commit "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")))
```

```sh
mess init --commit "$DISTRIBUTION_SHA" --overrides overrides.sexp "$REPO" prepared
cd prepared
mess sync
mess status --check
mess list --locked --json
```

Exact initialization requires a full commit and leaves HEAD detached.
Only fresh exact clones can install overrides. Each existing project ID
can appear once. Its path and parent remain fixed. Sync and status verify
the private overrides against the workspace ID and original lock. Listing
and locked validation still describe the tracked distribution. Updates
(including dry runs) are disabled with overrides. Create a new workspace
to change pins. Preserve local work before replacing damaged metadata.
The offline nested fork fixture lives in test/test_sync_cli.py.
