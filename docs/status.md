# Inspecting a workspace

Run from anywhere inside an initialized distribution, including a project clone.

```sh
mess status
mess status kernel libc -j 4
mess status --check --json
```

Use the same `--profile NAME` as sync to check a partial checkout.
Without IDs or a profile, status uses the manifest default or all projects.

Selection includes required parents, marked with an asterisk. Rows are sorted
by ID. The report compares each checkout with both the last installed commit
and the local lock. It never fetches, writes state or resumes a pending sync.

Status defaults to the CPU count recommended by OCaml, capped at eight.
Use `-j N` or `--jobs N` once, with a decimal value from 1 to 64.
One worker runs serially. Results keep their usual order at any limit.

## Reading the report

The human table displays abbreviated HEAD and locked commits. An attached
branch, staged changes, modifications, conflicts and untracked files can
coexist. A busy checkout can have an in-progress Git operation. Inspect it
with Git before continuing. An unexpected HEAD differs from the recorded
installation, even when it happens to match a newer pin.

Ahead and behind count commits reachable exclusively from HEAD and the
locked commit respectively. Diverged histories have both counts. These
numbers say nothing about the current remote branch. Unknown means there
is no usable pin or the commit is unavailable locally.

Missing projects can be created with sync. Inspect unmanaged paths,
marker mismatches, unsupported layouts and ownership conflicts manually.
An orphan warning names a previously managed checkout removed from the
manifest. Pending transitions are shown for the whole workspace. See
[interruption recovery](sync.md#ownership-and-interruption).

A missing lock still permits local inspection. A stale lock supplies pins
only for unchanged declarations in the same workspace. A malformed lock
produces diagnostics and exit 2 alongside available local observations.

## Automation

Normal inspection returns 0 even for dirty projects. Add `--check` to
return 1 unless all selected checkouts are clean, detached, correctly
owned and synchronized. The lock must be valid and workspace warnings
also fail the check. Input errors return 2, blocking conflicts 3, Git or
filesystem failures 4 and a concurrent writer 5.

`--json` emits a single schema 1 object on stdout. Check `success` for
inspection errors and `synchronized` for compliance. The report includes
workspace, lockfile, workspace conditions, errors, total selected rows
and the number needing attention. Workspace warnings are counted separately
from project deviations.

Each project includes its ID, path, implicit selection flag, full head,
installed and locked IDs, branch, relation, ahead and behind counts and
conditions. Unavailable values are null. A detached checkout has a null
branch. Use the relation and conditions together when displaying local work.
