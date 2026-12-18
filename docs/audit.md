# Workspace validation audit

The target is an ordinary local Linux checkout with one trusted owner.
The suite uses disposable repositories, local upload-pack and a temporary
home. It needs no credentials. Keep contributor work out of these fixtures.

## Review and findings

| Area | Evidence and disposition |
| --- | --- |
| Initialization | The destination guard covers cloning and no-replace publication. Interrupted publication leaves either an absent destination or a complete clone. Abandoned private staging directories and guards still require the documented manual review. |
| Validation and listing | Boundary tests, random bytes and structured mutations cover parser diagnostics. Read-only snapshots check paths, modes, inodes, modification times and file contents, including Git metadata. |
| Update | Exact pin resolution and moved-tag handling retain their existing tests. Failed temporary file synchronization preserved the old lock. Termination across replacement left a complete old or new lock. |
| Sync | The coordinator alone publishes projects. Tests cover pending creation, clone publication, advancement, state replacement, pending removal, protected edits and retries. Previously completed projects remain published. |
| Status | Shared readers report local divergence, unavailable objects, conflicts and pending state. Two incorrect reports were reproduced and corrected below. |

### Medium severity, branch display

Create a tag and branch called `topic` in the same checkout. Git's shortened
symbolic ref returned `heads/topic`. The adapter now removes only the literal
branch namespace from the full ref. The Git inspection test covers the collision.

### Medium severity, inconsistent ownership reporting

Insert an independent repository at the intermediate directory of a clean
managed checkout. Status previously returned success in check mode while sync
blocked publication. Both now check intermediate directories through the
same helper. Status also checks distribution ownership of the metadata path.
The safety suite checks the blocked sync and failing compliance result.

## Running the suites

```sh
nix develop
make check
make test-safety
make test-concurrency
make test-recovery
make test-fuzz SEED=12345 ITERATIONS=100000
make test-stress
make test-extended
```

Normal CI retains the fast safety and isolation fixtures and 64 deterministic
property iterations. Extended validation is manual in GitHub Actions.
Choose correctness, fuzz, stress, benchmarks or all. The project-size input
selects the benchmark profile, including when all suites are selected.
The run summary and any measurements are retained for 14 days.

Fuzzing defaults to seed 42 and 10,000 iterations. Replay a failure by setting
the printed seed and running through the failing iteration. The CLI sample
is capped at 200 processes. Reduce reproducible failures to small committed
fixtures. The stress test uses 100 nested projects, a protected edit and
offline passes at one, four and eight workers.

The Linux fault shim is compiled only for the recovery tests. It terminates
the fixture process at a specific destination or returns ENOSPC during
temporary-file fsync. This tests error handling without filling the host disk.
FIFO barriers coordinate real concurrent readers and writers after lock
acquisition. Neither technique adds a production command or runtime switch.

## Verification and limitations

Local x86-64 Linux checks passed in a fresh clone, including the extended
suites, 100,000 iterations at seed 12345, Nix package checks and packaged
CLI integration tests. See [measurements](benchmarks.md) for scale results.

The tests simulate process loss and selected I/O failures. They cannot
establish durability under power loss, hostile concurrent filesystem
replacement or every filesystem implementation. A workflow dispatch on
GitHub, native AArch64 execution and authenticated network operations remain
unverified. No known critical or high-severity preservation defect remained
in the tested cases.

Start dogfooding with disposable clones of a small distribution. Verify
recovery and checkout protection against real contributor workflows before
moving irreplaceable work. Keep the monorepo available during this trial.
