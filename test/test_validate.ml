open Mess_core

let read dir name =
  In_channel.with_open_bin
    ("fixtures/" ^ dir ^ "/" ^ name ^ ".sexp")
    In_channel.input_all

let parse = Manifest.parse

let () =
  List.iter
    (fun name -> assert (Result.is_ok (parse (read "valid" name))))
    [
      "minimal";
      "multiple-projects";
      "nested-projects";
      "forward-parent";
      "commit-selector";
      "comments";
    ];
  List.iter
    (fun (name, code, line, col) ->
      match parse (read "invalid" name) with
      | Error (e :: _)
        when e.code = code
             && e.primary.start.line = line
             && e.primary.start.column = col ->
          ()
      | _ -> failwith name)
    [
      ("duplicate-id", 201, 3, 12);
      ("duplicate-path", 204, 3, 22);
      ("path-traversal", 203, 2, 22);
      ("missing-parent", 208, 2, 86);
      ("invalid-remote", 205, 2, 35);
      ("conflicting-selectors", 103, 2, 79);
      ("invalid-commit", 206, 2, 68);
      ("unknown-field", 104, 2, 61);
      ("unsupported-format", 101, 1, 20);
      ("unterminated-string", 5, 1, 12);
    ]

let project ?(id = "a") ?(path = "a") ?(remote = "ssh://git@example.org/a")
    ?(branch = "main") ?(parent = "") () =
  Printf.sprintf {|(project "%s" (path "%s") (remote "%s") (branch "%s") %s)|}
    id path remote branch
    (if parent = "" then "" else "(parent \"" ^ parent ^ "\")")

let wrap x = {|(workspace (format 1) (name "OS") |} ^ x ^ ")"
let bad p = assert (Result.is_error (parse (wrap p)))

let () =
  let a = project () in
  assert (Result.is_ok (parse (wrap (a ^ project ~id:"b" ~path:"ab" ()))));
  List.iter
    (fun path -> bad (project ~path ()))
    [ ""; "/p"; "a/./x"; ".Git/x"; "x/.mess"; "a//b"; "C:/p"; "a/" ];
  List.iter
    (fun remote -> bad (project ~remote ()))
    [
      "file:///p";
      "ssh://u:p@h/a";
      "https://x?a";
      "https://x/a#b";
      "https://x";
      "https:///x";
      "ssh://u@h:99999/a";
    ];
  List.iter
    (fun branch -> bad (project ~branch ()))
    [ "-x"; "a..b"; "a/.b"; "x.lock"; "a@{b"; "a b"; "a~1"; "a//b"; "x." ];
  bad (project ~parent:"a" ());
  bad (a ^ project ~id:"b" ~path:"a/b" ());
  bad (a ^ project ~id:"b" ~path:"b" ~parent:"a" ());
  bad
    (a
    ^ project ~id:"b" ~path:"a/b" ~parent:"a" ()
    ^ project ~id:"c" ~path:"a/b/c" ~parent:"a" ());
  let errors =
    Result.get_error
      (parse (wrap (project ~id:"BAD" ~path:"." ~remote:"x" ~branch:"" ())))
  in
  assert (
    List.map (fun (d : Diagnostic.t) -> d.code) errors = [ 202; 203; 205; 206 ])
