# Selecting distribution revisions

The manifest describes which sources to follow. The lock records the exact
commits selected by a maintainer. Neither file describes local branch state.
Updating pins leaves all project working trees and indexes alone.

## Worker limits

Update resolves serially by default. Use `mess update --dry-run -j 4`
to opt into concurrent remote lookups. Supply `-j N` or `--jobs N`
once, using a decimal integer from 1 through 64. Parallel workers are
noninteractive. Configure credentials first. Requests for the same remote
share a session, and identical revisions resolve once per command.
Only the coordinator replaces the lock after every lookup and input check
succeeds. A failed resolution leaves the previous lock in place.

## Maintainer workflow

Initialize the distribution once with `mess init`. From any directory in the
workspace, run a full update to create the first lock at the distribution root.

```sh
mess update --dry-run
mess update
mess validate --locked
```

Review the new file and commit it alongside the manifest through Git.
When changing a subset of projects, name each one explicitly.

```sh
mess update kernel libc --dry-run
mess update kernel libc
git diff -- manifest.lock
```

Dry runs contact selected remotes and use disposable storage. They leave the
lock untouched. Updates never stage, commit or push files.

A full update reconciles added, removed and changed declarations. A partial
update needs a valid previous lock, an unchanged workspace name and matching
unselected pins. Unselected remotes are never queried. A removed project needs
a full update. Unknown IDs and repeated selections are errors.

## Offline verification

```sh
mess validate --locked --manifest examples/manifest.sexp
mess validate --locked --json
```

The first command works in the MESS repository with the
[example lock](../examples/manifest.lock). Its IDs are synthetic. The second
uses discovery, falling back to the current directory. Both expect a regular
`manifest.lock` beside the selected manifest. Plain validation ignores locks.

The check compares the workspace name and all declared IDs, parents, paths,
URLs and selectors. Each ID must have exactly one pin. Explicit commits must
equal their pins. Comments, whitespace and project order do not affect the
comparison. No Git, network, project checkout or prior initialization is
required for an explicit file.

An upstream branch can advance while the existing pair remains consistent.
A passing check says nothing about publisher identity, current object
availability or whether the selected components build together. Keep release
objects reachable and test the corresponding distribution before publishing.

## Format 1

```ebnf
lock   = "(" "lock" format workspace algorithm pin+ ")" ;
format = "(" "format" "1" ")" ;
workspace = "(" "workspace" string ")" ;
algorithm = "(" "object-format" '"sha1"' ")" ;
pin    = "(" "pin" string parent? path remote selector oid ")" ;
oid    = "(" "oid" string ")" ;
```

This describes the canonical output. Pin fields may be read in any order.
See [manifest syntax](manifest.md) for quoted strings, parent, path, remote
and selector rules. Each oid is exactly 40 lowercase hexadecimal characters.
Lock format versions are independent of manifest and local metadata versions.

Writers sort pins by bytewise project ID and emit two-space indentation,
LF endings and one final newline. No timestamps, host data or absolute
workspace paths are recorded. Readers allow 16 MiB, 1,000,000 tokens,
128 nested lists and 64 KiB per decoded string.

## Resolution and tag changes

Branches use the exact advertised remote head without downloading history.
Tags use an exact tag lookup and a shallow fetch in a temporary bare Git
repository. A changed advertisement during fetch fails the update. Nested
annotated tags are peeled to commits. Trees and blobs are rejected.

Explicit object IDs must themselves be commits. A server may deny fetching
a specific commit even when it exists. Check permissions and reachable refs.
MESS does not silently substitute another object or fetch a full history.

For the same project, remote and tag name, a different resolved commit
blocks the entire update. Inspect the full old and new IDs and verify the
change with the publisher. Accept only the reviewed target.

```sh
mess update libc --accept-moved-tag libc=0123456789abcdef0123456789abcdef01234567
```

Repeat the option for multiple projects. It applies only to this invocation
and works with dry runs. A further movement, an unused acceptance or an
unselected project fails. Changing the declared remote or tag explicitly
changes the source, so review those manifest diffs separately.

## Publication and recovery

Writers take an advisory lock on `.mess/operation.lock`. The filename can
remain after exit. The operating system releases the lock when the writer
exits. Leave the file in place. A busy workspace returns 5.

MESS parses the entire candidate, verifies it against the manifest and
rechecks input identity and bytes before publication. Byte-identical output
leaves the existing file untouched. New files use no-replace publication.
Replacements preserve ordinary permission bits. A synchronized temporary
file is renamed beside the destination, then the directory is synchronized.

A failure before rename leaves the old lock intact. If directory synchronization
fails after rename, inspect the result and run locked validation before retrying.
Advisory locking coordinates MESS writers. External editors can still race the
final input check. Avoid concurrent manual edits.

For a malformed lock, inspect the diff and recover a known-good copy through
Git or explicitly move the broken file aside before a full update. Removing
the previous lock also removes the baseline for detecting moved tags.
Never discard the old pins without reviewing them.

## CI contract

Append `--json` to update or locked validation. Stdout contains a single
JSON object. Check the exit status as well as the response.

```json
{"schema":1,"command":"validate","workspace":"SaeOS","success":true,"locked":true,"projects":3,"pins":3,"errors":[]}
```

Updates include dry_run, changed, written and an ID-sorted projects array.
Each entry has id, state, previous and resolved. Revisions are full IDs.
States are new, updated, unchanged, removed, preserved and blocked.
Unavailable values use JSON null. A failure before planning can have no
project entries. Errors include a code, message and source coordinates when
available. Validation counts are unavailable on failure.

| Exit | Meaning |
| --- | --- |
| 0 | Successful check or update, including a dry run |
| 1 | Missing or inconsistent lock during offline verification |
| 2 | Invalid input, schema or selection |
| 3 | Moved tag, unsafe path or concurrent input change |
| 4 | Git, transport or filesystem failure |
| 5 | Another writer holds the workspace lock |

## Listing projects offline

Run `mess list` for declarations or `mess list --locked` for full pins.
Both accept `--json` and `--manifest FILE` in any order. Unlocked listing
ignores the lock. Locked listing validates the pair before emitting any rows.
Projects retain manifest order, even if pins are ordered differently.

[Schema 1 example](../examples/list-locked.json) shows the locked result.
Check the process status, command, schema, success and locked fields.
Each project includes its ID, checkout path, nullable checkout parent,
remote, selector kind and value, and commit. Unlocked JSON uses null for
object_format and commit, even with a direct commit selector. On failure
projects is empty and errors follows the locked validation format and exits.
