open Planner

type options = { ids : string list; dry_run : bool; offline : bool; jobs : int }

type row = {
  id : string;
  path : string;
  implicit : bool;
  mutable current : Oid.t option;
  target : Oid.t option;
  mutable action : Planner.action;
  mutable result : string;
  mutable conditions : string list;
}

type report = {
  workspace : string;
  rows : row list;
  mutable errors : (int * string) list;
  mutable applying : bool;
}

type task = {
  pin : Lockfile.pin;
  row : row;
  record : State.entry option;
  observed : Inventory.t;
  next : State.entry;
  download : bool;
  children : string list;
}

let path = Filename.concat

let record entries id =
  List.find_opt (fun (e : State.entry) -> e.id = id) entries

let upsert entries (e : State.entry) =
  e :: List.filter (fun (r : State.entry) -> r.id <> e.id) entries

let capture f =
  try Ok (f ()) with
  | Fs.Failure (c, msg) -> Error (c, msg)
  | Sys_error msg -> Error (300, msg)
  | Unix.Unix_error (e, op, p) ->
      Error (300, Printf.sprintf "%s %s: %s" op p (Unix.error_message e))
  | Sys.Break -> Error (760, "synchronization interrupted")

let warn row msg = row.conditions <- msg :: row.conditions

let fail report row (code, msg) =
  row.result <- (if report.applying then "failed" else "blocked");
  if not report.applying then row.action <- Block (code, msg);
  warn row msg;
  report.errors <-
    (code, row.id ^ " (" ^ row.path ^ "): " ^ msg) :: report.errors

let execute opts root =
  let meta = path root ".mess" in
  let config = Fs.snapshot ~limit:Lexer.max_bytes (path meta "config.sexp") in
  let w =
    match Fs.contents config with
    | None -> Fs.fail 450 "missing workspace metadata"
    | Some data -> Config.uuid (Config.decode data)
  in
  let ms, ls, ws, lock = Update.locked (path root Config.manifest) in
  let selected = Selection.select opts.ids lock.pins in
  Git.available ();
  ignore (Git.inspect root);
  let inputs = [ config; ms; ls ] in
  let state, entries = State.load root w in
  let state = ref state and entries = ref entries in
  let check_inputs () =
    List.iter Fs.verify inputs;
    Fs.verify !state
  in
  let save e =
    let all = upsert !entries e in
    State.save w !state all;
    let s, items = State.load root w in
    state := s;
    entries := items
  in
  (match Pending.load root w with
  | None -> ()
  | Some t ->
      if
        opts.dry_run
        || not
             (List.exists
                (fun ((pin : Lockfile.pin), _) -> pin.project.id = t.entry.id)
                selected)
      then Fs.fail 751 "pending transition requires a full mess sync";
      let recovery = Pending.recover root w !entries lock.pins t in
      check_inputs ();
      if recovery = Pending.Finish then save t.entry;
      Pending.clear root w t);
  let declared = List.map (fun (p : Project.project) -> p.path) ws.projects in
  let retained = List.map (fun (e : State.entry) -> e.path) !entries in
  let paths = declared @ retained in
  let orphaned =
    List.filter_map
      (fun (e : State.entry) ->
        if List.exists (fun (p : Project.project) -> p.id = e.id) ws.projects
        then None
        else
          Some
            {
              id = e.id;
              path = e.path;
              implicit = false;
              current = None;
              target = None;
              action = Orphan;
              result = "preserved";
              conditions =
                [ "removed from manifest; retained without modification" ];
            })
      !entries
  in
  let rows =
    List.map
      (fun ((pin : Lockfile.pin), implicit) ->
        {
          id = pin.project.id;
          path = pin.project.path;
          implicit;
          current = None;
          target = Some pin.oid;
          action = Keep;
          result = "pending";
          conditions = [];
        })
      selected
  in
  let report =
    {
      workspace = ws.name;
      rows = rows @ orphaned;
      errors = [];
      applying = false;
    }
  in
  (* An intermediate directory may be a declared parent, never an
     unrelated Git checkout or a second workspace. Inspect top-down. *)
  let ancestors relative =
    let rec walk prefix = function
      | [] | [ _ ] -> ()
      | part :: rest -> (
          let next = if prefix = "" then part else path prefix part in
          let dir = path root next in
          match Fs.kind dir with
          | None -> ()
          | Some Unix.S_DIR ->
              if
                Fs.kind (path dir ".mess") <> None
                || Fs.kind (path dir ".git") <> None
                   && not (List.mem next declared)
              then Fs.fail 711 ("foreign checkout at " ^ next);
              walk next rest
          | _ -> Fs.fail 711 ("unsafe ancestor " ^ next))
    in
    walk "" (String.split_on_char '/' relative)
  in
  let distribution () =
    let lookup = Ownership.index (Git.tracked root) in
    if lookup ".mess" <> None then Fs.fail 711 "distribution tracks .mess";
    fun row ->
      ancestors row.path;
      match lookup row.path with
      | None -> ()
      | Some f -> Fs.fail 711 ("distribution tracks " ^ String.escaped f)
  in
  let check_root = distribution () in
  let plan ((pin : Lockfile.pin), _) row =
    let p = pin.project in
    check_root row;
    List.iter
      (fun (e : State.entry) ->
        if
          e.id <> p.id
          && (String.equal
                (String.lowercase_ascii e.path)
                (String.lowercase_ascii p.path)
             || String.starts_with ~prefix:(e.path ^ "/") p.path
                && not (List.mem e.path declared))
        then Fs.fail 711 "different recorded checkout owns this path")
      !entries;
    let old = record !entries p.id in
    (match old with
    | Some entry when entry.path <> p.path || entry.remote <> p.remote ->
        Fs.fail 713
          "managed project moved or changed remote; use a fresh workspace"
    | _ -> ());
    let observed = Inventory.inspect root w old p in
    row.current <-
      (match observed with Missing -> None | Present s -> Some s.head);
    let action = Planner.decide old pin.oid observed in
    row.action <- action;
    (match action with
    | Block (code, msg) -> Fs.fail code msg
    | Protect msg ->
        row.result <- "preserved";
        warn row msg
    | Keep -> row.result <- "unchanged"
    | _ -> ());
    if p.parent = None && not (Git.ignored root p.path) then
      warn row "missing distribution ignore rule";
    let children = Checkout.children p.path paths in
    let dir = path root p.path in
    let download =
      action = Clone || (action = Advance && not (Git.has_commit dir pin.oid))
    in
    if download && opts.offline then
      Fs.fail 730 ("unavailable offline: " ^ Oid.to_string pin.oid);
    if download && opts.dry_run then
      warn row "requires download and target verification";
    if action <> Clone then
      Checkout.check_tree ~root ~dir ~children ~simulate:true
        ~target:
          (if action = Advance && not download then Some pin.oid else None);
    if opts.dry_run && action = Advance && children <> [] then
      warn row "target ignore rules require preparation";
    let checkout =
      match (observed, old) with
      | Present _, Some e -> e.checkout
      | _ -> if opts.dry_run then "" else Config.uuid (Config.create ())
    in
    let next =
      State.
        {
          id = p.id;
          path = p.path;
          remote = p.remote;
          checkout;
          installed = pin.oid;
        }
    in
    { pin; row; record = old; observed; next; download; children }
  in
  let tasks =
    List.map2
      (fun item row ->
        match capture (fun () -> plan item row) with
        | Error err ->
            fail report row err;
            None
        | Ok task -> Some task)
      selected rows
    |> List.filter_map Fun.id
  in
  let work stage =
    (* Refuse metadata overflow before touching any working tree. *)
    let candidate =
      List.fold_left
        (fun all t ->
          match t.row.action with
          | Clone | Advance -> upsert all t.next
          | _ -> all)
        !entries tasks
    in
    ignore (State.decode w (State.encode w candidate));
    let staged t = path stage t.next.checkout in
    let actual t = path root t.row.path in
    let prepare t =
      match t.row.action with
      | Clone -> Checkout.stage (staged t) w t.next
      | Advance ->
          Git.ensure_commit ~offline:opts.offline (actual t)
            (Git.source t.next.remote) t.next.installed
      | _ -> ()
    in
    let jobs =
      List.filter_map
        (fun t ->
          if t.download then Some (t.row.id, fun () -> prepare t) else None)
        tasks
    in
    (match Scheduler.run ~jobs:opts.jobs jobs with
    | Ok () -> ()
    | Error (id, c, msg) ->
        let row = List.find (fun row -> row.id = id) rows in
        fail report row (c, msg));
    let verify check_root t =
      check_root t.row;
      let latest = Inventory.inspect root w t.record t.pin.project in
      if latest <> t.observed then
        Fs.fail 724 "checkout changed during synchronization";
      let dir = if t.row.action = Clone then staged t else actual t in
      if t.row.action = Clone then Checkout.verify dir w t.next;
      Checkout.check_tree ~root ~dir ~children:t.children ~simulate:false
        ~target:(if t.row.action = Advance then Some t.pin.oid else None)
    in
    if report.errors = [] then (
      check_inputs ();
      let check = distribution () in
      List.iter
        (fun t ->
          match capture (fun () -> verify check t) with
          | Ok () -> ()
          | Error err -> fail report t.row err)
        tasks);
    let apply t =
      check_inputs ();
      verify (distribution ()) t;
      (match t.pin.project.parent with
      | None -> ()
      | Some id ->
          let parent = List.find (fun parent -> parent.row.id = id) tasks in
          let parent_dir = actual parent in
          let s =
            Inventory.inspect root w (record !entries id) parent.pin.project
          in
          (match s with
          | Present o when o.head = parent.pin.oid && not o.busy -> ()
          | _ -> Fs.fail 741 "parent checkout changed");
          Checkout.check_tree ~root ~dir:parent_dir ~target:None
            ~children:parent.children ~simulate:false);
      let previous = if t.row.action = Clone then None else t.row.current in
      let pending = Pending.{ entry = t.next; previous } in
      let dir = Checkout.destination root t.row.path in
      Pending.start root w pending;
      report.applying <- true;
      if t.row.action = Clone then (
        Fs.publish (staged t) dir;
        Fs.sync_dir (Filename.dirname dir);
        Checkout.verify dir w t.next)
      else Checkout.advance dir w t.next;
      Checkout.check_tree ~root ~dir ~target:None ~children:t.children
        ~simulate:false;
      save t.next;
      Pending.clear root w pending;
      t.row.result <- "completed"
    in
    List.iter
      (fun t ->
        if report.errors = [] && t.row.result = "pending" then
          match capture (fun () -> apply t) with
          | Ok () -> ()
          | Error err -> fail report t.row err)
      tasks
  in
  check_inputs ();
  (if opts.dry_run then
     List.iter
       (fun r -> if r.result = "pending" then r.result <- "planned")
       rows
   else if
     report.errors = [] && List.exists (fun r -> r.result = "pending") rows
   then
     match capture (fun () -> Fs.temporary meta work) with
     | Ok () -> ()
     | Error err -> report.errors <- err :: report.errors);
  report.errors <- List.rev report.errors;
  report

let run opts =
  let root =
    match Workspace.discover (Sys.getcwd ()) with
    | None -> Fs.fail 700 "mess sync requires an initialized workspace"
    | Some root -> root
  in
  let guard =
    if opts.dry_run then Operation_lock.with_reader
    else Operation_lock.with_writer
  in
  guard root (fun () -> execute opts root)
