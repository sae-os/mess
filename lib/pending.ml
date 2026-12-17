type t = { entry : State.entry; previous : Oid.t option }
type recovery = Finish | Retry

let path root = Filename.concat root ".mess/pending.sexp"
let snapshot root = Fs.snapshot ~limit:1048576 (path root)

let encode w t =
  let kind, old =
    match t.previous with
    | None -> ("clone", "")
    | Some oid -> ("advance", Oid.to_string oid)
  in
  Printf.sprintf "(pending (format 1) (operation %s) (previous %S)\n%s)\n" kind
    old
    (State.encode w [ t.entry ])

let bad () =
  Fs.fail 751
    "pending operation differs from workspace or lock; inspect checkout before \
     retrying"

let load root w =
  let open Sexp in
  Option.map
    (fun data ->
      match Parser.parse data with
      | Ok
          {
            value =
              List
                [
                  { value = Atom "pending"; _ };
                  _;
                  _;
                  { value = List [ _; { value = Quoted s; _ } ]; _ };
                  node;
                ];
            _;
          } -> (
          let previous =
            if s = "" then None
            else match Oid.parse s with None -> bad () | v -> v
          in
          let span = node.span in
          let state =
            String.sub data span.start.offset
              (span.stop.offset - span.start.offset)
          in
          match State.decode w state with
          | [ entry ] ->
              let t = { entry; previous } in
              if data <> encode w t then bad ();
              t
          | _ -> bad ())
      | _ -> bad ())
    (Fs.contents (snapshot root))

let start root w t =
  let snap = snapshot root in
  if Fs.contents snap <> None then bad ();
  Fs.replace ~private_file:true ~inputs:[] snap (encode w t)

let clear root w t =
  if load root w <> Some t then bad ();
  Unix.unlink (path root);
  Fs.sync_dir (Filename.dirname (path root))

let recover root w entries pins t =
  let e = t.entry in
  let pin =
    match
      List.find_opt (fun (p : Lockfile.pin) -> p.project.id = e.id) pins
    with
    | Some pin -> pin
    | None -> bad ()
  in
  if
    pin.project.path <> e.path
    || pin.project.remote <> e.remote
    || pin.oid <> e.installed
  then bad ();
  let record = List.find_opt (fun (r : State.entry) -> r.id = e.id) entries in
  let prior =
    match (t.previous, record) with
    | Some old, Some r -> r = { e with installed = old }
    | None, None -> true
    | None, Some r ->
        r.remote = e.remote && r.path = e.path && r.checkout <> e.checkout
    | _ -> false
  in
  if (not prior) && record <> Some e then bad ();
  match Inventory.inspect root w (Some e) pin.project with
  | Missing when prior && t.previous = None -> Retry
  | Present s when s.branch = None && (not s.dirty) && not s.busy ->
      if s.head = e.installed then Finish
      else if prior && Some s.head = t.previous then Retry
      else bad ()
  | _ -> bad ()
