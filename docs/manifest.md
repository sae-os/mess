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

## Grammar

```ebnf
document  = "(" "workspace" format name project+ ")" ;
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
Strings use double quotes. The only escapes are `\\"` for a quote and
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
