# Synchronizing a workspace

Run these commands anywhere inside the initialized distribution.

```sh
mess validate --locked
mess sync --dry-run
mess sync -j 4
```

Sync reads the manifest and lock together. It never refreshes a branch tip
or writes the lock. If the lock is missing or stale, check that you have
matching distribution files. Maintainers can [resolve new pins](lockfiles.md)
with `mess update` and review the diff separately.

## Selection and downloads

Use `--profile NAME` for a [named selection](manifest.md#checkout-profiles).
Without IDs or a profile, sync uses the manifest default or all projects. For example, if the kernel
owns `src` and libc owns `src/libc`, `mess sync libc` also selects the kernel.
Selecting only the kernel leaves libc at its current revision. The parent
must leave the child path free and ignore it in the target revision.
Keep this rule in the parent repository's committed Git ignore files.

New projects get full clones with detached HEAD at the exact pin.
Even an empty existing directory blocks creation. Inspect unexpected
occupants yourself. MESS never adopts a matching clone or deletes an
obsolete checkout. Removed projects can appear as orphans.

* `--dry-run` inspects local state without fetching or changing files.
  A proposed action can still fail when its target tree becomes available.
* `--offline` permits real checkout changes using existing local objects.
  Missing clones and unavailable objects require an online run.
* `--jobs N` or `-j N` bounds parallel inspection, preflight and preparation from 1 to 64 workers
  (default 4). Configure credentials in advance for parallel downloads.
  Checkout changes run serially, parents first. The same limit applies to dry runs.

## Working on a project

```sh
cd src/libc
git switch -c syscall-support
# Edit, test and commit using ordinary Git.
```

A branch or edits at the requested pin can stay in place. If a selected
checkout must move, a local branch, unexpected HEAD or local changes can
block the entire selection before any working tree changes. Inspect
`git status` and `git log` there. Save work on a branch, then return to
the previously synchronized commit with `git switch --detach <old-pin>`.
Retry sync. Avoid concurrent manual edits during a run.

## Ownership and interruption

Keep the workspace's private `.mess/state.sexp` and each managed clone's
`.git/mess.sexp` together. They associate a checkout with its workspace.
Do not commit, fabricate or copy these records between clones.

Preparation can download Git objects before a later check fails. Publication
is per project. A runtime failure can leave earlier projects updated.
The writer records a transition in `.mess/pending.sexp` before applying it.
After interruption, preserve the lock and retry sync with the same selection.
MESS checks the recorded transition against the actual checkout before
continuing. Update is blocked while recovery is pending. If state disagrees,
preserve the metadata and local work for inspection. Never clear a pending
record just to bypass a conflict.

## Progress and logging

Interactive sync shows one progress bar on stderr. The counter resets for
each phase and counts projects processed in that phase. A large clone
can take time without moving the counter. The final report on stdout lists
the outcome for each project.

- `mess sync -v` or `--verbose` logs elapsed seconds and project activity.
- `mess sync -q` or `--quiet` prints the final summary or errors only.
- Redirected stderr, `CI` and `TERM=dumb` use plain lines without cursor controls.
- `--json` suppresses progress even when combined with `-v` or `-q`.

Choose at most one verbosity flag. Dry runs report inspection and skip downloads.

## Automation

`mess sync --dry-run --json` emits one JSON object on stdout. Schema 1
includes command, workspace, success, dry_run, offline, jobs, selection
(all or partial), projects and errors. Projects are sorted by ID and
include path, current and target object IDs (null when absent), action,
result, implicit ancestor selection and conditions. Actions are clone,
advance, keep, protect, block and orphan. Check success and the exit code
before using the result. Errors include a diagnostic code and message.

Exit 1 indicates lock problems, 2 invalid input, 3 a conflict, 4 an
operational failure and 5 a busy workspace. Exit 0 indicates success.
