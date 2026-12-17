# Distribution workspaces

A distribution repository owns its root manifest, integration tests and build
configuration. MESS adds private metadata. Each declared project reserves
a future checkout path. Git handles revisions, branches and contributions.

## Initialize

From the MESS source checkout, try an existing distribution with Nix.

```sh
nix run . -- init /absolute/path/to/distribution ./my-workspace
```

With the executable on PATH, choose one of the following workflows.

```sh
mess init https://example.org/saeos.git
mess init --ref v1.0 ssh://git@example.org/saeos.git release
mess init ../distribution local
```

URLs are illustrative. HTTPS and explicit SSH URLs follow the
[manifest remote rules](manifest.md). For local sources use an absolute
path or start with `./` or `../`. Local clones use Git transport without
hardlinks. The packaged binary prefers Git on PATH and supplies a fallback.

Omit the destination to use the repository basename without a trailing
`.git`. Choose a new directory under an existing parent. MESS refuses
existing destinations, including empty directories and symlinks.

The default checkout follows the remote default branch. Select a branch
with `--ref` to track it. A tag or full 40-character lowercase commit ID
selects a detached HEAD. Ambiguous branch and tag names fail. The selected
commit must be available in the clone. Submodules are never initialized.

To adopt an existing distribution, run these commands instead.

```sh
git clone https://example.org/saeos.git
cd saeos
mess init
```

Run bare init at the exact root of an ordinary checkout with a commit.
It reads the working copy of the manifest, preserves HEAD, the index,
local edits and remotes, and does not fetch. Bare repositories, linked
worktrees, nested workspaces and repeated initialization are rejected.

## Layout and ownership

A possible SaeOS layout immediately after initialization is shown below.

```text
saeos/
├── .git/
├── .mess/
│   └── config.sexp
├── manifest.sexp
├── Makefile
├── Cargo.toml
└── tests/
```

A distribution can declare `sources/kernel` and `sources/libc` and
track a root ignore rule for `/sources/`. The build system chooses how
to use those directories. MESS has no required source prefix and does
not create the declared projects in this release.

Keep configuration outside project paths. Initialization checks both
HEAD and the index, including staged additions, staged deletions and
submodule entries. A tracked file at or under a checkout path, a tracked
file blocking an ancestor or a tracked `.mess` path is a conflict.
Symlinks at project paths or along their ancestors are rejected.

Missing and empty checkout directories are fine. Untracked occupants,
including existing repositories, remain untouched and generate W401.
A missing ignore rule generates W402. Warnings do not grant MESS
ownership of those files. Unrelated directories are ignored.

MESS registers `/.mess/` in the local Git exclude file when needed.
It never edits the tracked ignore file. A distribution should avoid
explicitly re-including private metadata in its own ignore rules.

## Discovery and metadata

`mess list` and `mess validate` resolve their input in this order.

1. An explicit `--manifest FILE`, relative to the caller when appropriate.
2. The root manifest of the nearest initialized workspace, even across
   nested Git repositories.
3. The current directory's manifest outside a workspace.

Discovery requires no Git executable. A broken or symlinked metadata
directory stops discovery. Plain validation checks declarations only.
Add [`--locked`](lockfiles.md) to compare them with `manifest.lock`.
Initialization checks distribution ownership. [Sync](sync.md) checks project destinations again before checkout.

```scheme
(config
  (format 1)
  (workspace-id "9a258baa-417c-4fa4-9b30-a844cfec8356")
  (manifest "manifest.sexp"))
```

The configuration uses this fixed field order and a randomly generated
UUIDv4. Its format version is independent of the manifest format.
It stores no remote credentials or absolute paths. Move the workspace
as one directory. Keep metadata private and out of distribution commits.

## Failures and recovery

New clones are prepared in a private sibling staging directory.
Existing checkouts stage only their new metadata. Publication uses a
Linux no-replace rename. A conflicting destination is never overwritten.
Concurrent attempts can report a busy initializer or an existing
destination if another process has already finished.

After an abrupt termination, verify that no initializer is running before
inspecting leftover `.mess-init-*` directories or `.mess-lock-*` guards
in the parent. Existing clones can have a stale `.git/mess-init.lock`
directory. Remove only a verified empty stale guard. Preserve unknown
contents for review. An exclusion added before interruption can remain
in the Git exclude file and is safe to reuse.

Use a trusted local workspace. Avoid concurrent manual changes to paths
or Git metadata during initialization. On a failed clone, check credentials
and the requested ref with Git. MESS suppresses raw Git error text to avoid
exposing credentials. See the README for exit codes.
