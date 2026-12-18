open Mess_core
open Lockfile

let () =
  let source =
    {|(workspace (format 1) (name "OS")
 (project "a" (path "a") (remote "https://host/a") (branch "main"))
 (project "b" (path "a/b") (parent "a") (remote "ssh://git@host/b") (tag "v1")))|}
  in
  let ws, doc = Result.get_ok (Manifest.located (";comment\n" ^ source)) in
  let oid = Option.get (Oid.parse (String.make 40 'a')) in
  let pins = List.rev_map (fun project -> { project; oid }) ws.projects in
  let lock = { workspace = ws.name; object_format = Sha1; pins } in
  let check_with doc l = check doc (Result.get_ok (decode (encode l))) in
  assert (check_with doc lock = []);
  assert (List.map fst (Update.ordered_pins ws lock) = ws.projects);
  let bad l = assert (check_with doc l <> []) in
  bad { lock with workspace = "other" };
  bad { lock with pins = List.tl pins };
  let child = List.hd pins in
  let parent = List.hd (List.tl pins) in
  let p = child.project in
  List.iter
    (fun project -> bad { lock with pins = [ parent; { child with project } ] })
    [
      { p with remote = "https://host/c" };
      { p with revision = Branch "v1" };
      { p with path = "c"; parent = None };
    ];
  let other = { p with path = "c"; id = "c"; parent = None } in
  bad { lock with pins = { child with project = other } :: pins };
  let direct = { p with revision = Commit (String.make 40 'b') } in
  let direct_lock =
    Result.get_ok
      (decode
         (encode
            { lock with pins = [ parent; { child with project = direct } ] }))
  in
  assert (List.length (check direct_lock.doc direct_lock) = 1)

let () =
  let ws, doc =
    Result.get_ok (Manifest.located (Fs.read "fixtures/valid/minimal.sexp"))
  in
  let pin =
    {
      project = List.hd ws.projects;
      oid = Option.get (Oid.parse (String.make 40 'a'));
    }
  in
  let baseline =
    { workspace = ws.name; object_format = Sha1; pins = [ pin ] }
  in
  let row id url hash =
    Printf.sprintf "(project %S (remote %S) (commit %S))" id url hash
  in
  let ok = row pin.project.id "https://fork/x" (String.make 40 'b') in
  let apply rows =
    Overrides.apply ("(overrides (format 1)" ^ rows ^ ")") ws baseline
  in
  let effective, lock = apply ok in
  assert (
    (List.hd effective.projects).remote = "https://fork/x"
    && (List.hd lock.pins).oid <> pin.oid);
  assert (check doc (Result.get_ok (decode (encode baseline))) = []);
  List.iter
    (fun s ->
      match apply s with
      | exception Fs.Failure (450, _) -> ()
      | _ -> failwith "accepted invalid override")
    [
      ok ^ ok;
      row "unknown" "https://host/x" (String.make 40 'b');
      row "a" "file:///tmp" (String.make 40 'a');
      row "a" "https://host/x" "short";
      "(path \"new\")";
    ]
