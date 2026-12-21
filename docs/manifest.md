# Manifest format 1

A UTF-8 file contains a single declarative S-expression.
There is no evaluation, interpolation, inclusion or command execution.

```scheme
(workspace
  (format 1)
  (name "Example")
  (project "system"
    (path "src")
    (remote "https://example.org/system.git")
    (branch "main"))
  (project "tools"
    (parent "system")
    (path "src/tools")
    (remote "ssh://git@example.org/tools.git")
    (tag "v1.0")))
```

## Checkout profiles

Add these declarations after the workspace name to select the example's tools:

```scheme
(default-profile "full")
(profile "development" (projects "tools"))
```

A workspace needs at least one project. Profile names follow project ID rules
and must be unique. Each profile lists one or more distinct project IDs, which
may be declared later. The built-in `full` selects every project and cannot be
redefined. At most one default may be set. It must name a declared profile or
`full`, which is also the fallback when no default is set.

Use `mess sync --profile development` and `mess status --profile development`.
Both commands include required checkout parents. Explicit project IDs override
the default and cannot be combined with a profile flag. Selection lasts for
one command. Switching profiles leaves other checkouts in place.
Profiles do not infer build dependencies or change lockfile contents.
Listing, validation and updates still operate on the full manifest unless
given their own explicit project selection.

## Grammar

```ebnf
document  = "(" "workspace" format name (project | profile | default)+ ")" ;
profile   = "(" "profile" string "(" "projects" string+ ")" ")" ;
default   = "(" "default-profile" string ")" ;
format    = "(" "format" "1" ")" ;
name      = "(" "name" string ")" ;
project   = "(" "project" string field+ ")" ;
field     = parent | path | remote | selector ;
parent    = "(" "parent" string ")" ;
path      = "(" "path" string ")" ;
remote    = "(" "remote" string ")" ;
selector  = "(" "branch" string ")"
          | "(" "tag" string ")"
          | "(" "commit" string ")" ;
```

Parentheses delimit lists. Spaces, tabs, CR and LF separate atoms.
A semicolon outside a string starts a comment ending at LF or EOF.
Strings use double quotes. The only escapes are `\"` for a quote and
`\\` for a backslash. NUL bytes and malformed UTF-8 are rejected even
in comments. Bare atoms and quoted strings are distinct.

Limits are 4 MiB of input, 128 nested lists, 250,000 tokens including
parentheses, and 64 KiB per decoded string. Limits are inclusive.

## Declarations

Format and name must occur once in the order shown. A printable,
nonblank name and at least one project are required. Project fields can
appear in any order. Unknown forms and repeated fields are errors.

- IDs are unique and match `[a-z][a-z0-9._-]*`.
- Each project requires one path, one remote and exactly one selector.
- Paths are relative. Separate components with a single slash.
  Each component uses ASCII letters, digits, dots, underscores or hyphens.
  Empty components, `.`, `..`, `.git` and `.mess` are excluded.
  Reserved components and duplicate paths are checked without regard to case.
- Declare the nearest enclosing project's ID in a single parent field.
  The parent may appear later. Its path must match the child's prefix
  including case and end at a component boundary. For example, `src/lib`
  does not enclose `src/libc`. Omit parent for top-level projects.
- Use `https://host/path` or `ssh://[user@]host/path`. Hosts use DNS-style
  labels and may include a decimal port from 1 to 65535. SSH usernames use
  the portable path character set. A nonempty repository path is required.
  Passwords, query strings, fragments, backslashes and spaces are forbidden.
  Never place credentials in a manifest. Diagnostics can display source lines.
- Branches and tags are short names such as `main` or `release/v1`.
  Empty names, leading hyphens, trailing dots, empty slash components,
  components starting with a dot or ending in `.lock`, double dots and
  `@{` are invalid. Names exclude ASCII whitespace, control characters,
  tilde, caret, colon, question mark, asterisk, opening bracket and backslash.
  Branches also exclude `HEAD`.
- A commit is a full 40-character lowercase hexadecimal SHA-1 object ID.
  For example, replace a branch field with
  `(commit "0123456789abcdef0123456789abcdef01234567")`.

## Diagnostics

Locations use one-based lines and Unicode scalar columns. Internally the
reader retains byte offsets. Duplicate fields and IDs include the earlier
declaration. Syntax and decoding errors stop processing. Independent
semantic errors are sorted by source location and the CLI shows up to 20.

| Codes | Meaning |
| --- | --- |
| E001–E049 | Input encoding, tokens, escapes and lexical limits |
| E050–E099 | List structure and nesting |
| E100–E199 | Workspace or field shape |
| E200–E299 | Invalid values and project relationships |
| E300–E399 | File access failures |
