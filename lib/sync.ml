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
  requested : string list;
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

type event =
  | Reading
  | Selected of string * int * int
  | Phase of string * int
  | Starting of string * string
  | Finished of string

let execute progress profile opts root =
  progress Reading;
  let meta = path root ".mess" in
  let config = Fs.snapshot ~limit:Lexer.max_bytes (path meta "config.sexp") in
  let cfg =
    match Fs.contents config with
    | None -> Fs.fail 450 "missing workspace metadata"
    | Some data -> Config.decode data
  in
  let ms, ls, ws, lock = Update.locked (path root Config.manifest) in
  let w = Config.uuid cfg in
  let ws, lock, os = Overrides.effective root cfg ws lock in
  let requested = Selection.resolve ws.profiles profile opts.ids in
  let selected = Selection.select requested lock.pins in
  let selection =
    if opts.ids <> [] then "explicit projects"
    else Option.value profile ~default:ws.profiles.default
  in
  progress (Selected (selection, List.length selected, opts.jobs));
  Git.available ();
  ignore (Git.inspect root);
  let inputs = [ config; ms; ls; os ] in
  let state, entries = State.load root w in
  let records = Hashtbl.create 32 in
  List.iter (fun (e : State.entry) -> Hashtbl.add records e.id e) entries;
  let state = ref state and entries = ref entries in
  let check_inputs () =
    List.iter Fs.verify inputs;
    Fs.verify !state
  in
  let save e =
    let all = upsert !entries e in
    let s, items = State.save root w !state all in
    state := s;
    entries := items;
    Hashtbl.replace records e.id e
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
  let children_of = Checkout.child_index (declared @ retained) in
  let ids = Hashtbl.create 32
  and paths = Hashtbl.create 32
  and owners = Hashtbl.create 32
  and removed = Hashtbl.create 32 in
  List.iter
    (fun (p : Project.project) ->
      Hashtbl.add ids p.id ();
      Hashtbl.add paths p.path ())
    ws.projects;
  List.iter
    (fun (e : State.entry) ->
      Hashtbl.add owners (String.lowercase_ascii e.path) e.id;
      if not (Hashtbl.mem paths e.path) then Hashtbl.add removed e.path e.id)
    !entries;
  let conflict p id =
    let other map key =
      match Hashtbl.find_opt map key with
      | Some owner -> owner <> id
      | None -> false
    in
    let rec above path =
      path <> "." && (other removed path || above (Filename.dirname path))
    in
    other owners (String.lowercase_ascii p) || above (Filename.dirname p)
  in
  let orphaned =
    List.filter_map
      (fun (e : State.entry) ->
        if Hashtbl.mem ids e.id then None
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
      requested;
      workspace = ws.name;
      rows = rows @ orphaned;
      errors = [];
      applying = false;
    }
  in
  let distribution () =
    let lookup = Ownership.index (Git.tracked root) in
    if lookup ".mess" <> None then Fs.fail 711 "distribution tracks .mess";
    fun row ->
      Ownership.check_ancestors root (Hashtbl.mem paths) row.path;
      match lookup row.path with
      | None -> ()
      | Some f -> Fs.fail 711 ("distribution tracks " ^ String.escaped f)
  in
  let check_root = distribution () in
  let ignored =
    Git.ignored_paths root
      (List.filter_map
         (fun ((p : Lockfile.pin), _) ->
           if p.project.parent = None then Some p.project.path else None)
         selected)
  in
  let plan ((pin : Lockfile.pin), _) row =
    let p = pin.project in
    check_root row;
    if conflict p.path p.id then
      Fs.fail 711 "different recorded checkout owns this path";
    let old = Hashtbl.find_opt records p.id in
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
    if p.parent = None && not (ignored p.path) then
      warn row "missing distribution ignore rule";
    let children = children_of p.path in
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
  (* Forked workers return their own copies of rows. Apply the observations
     to the coordinator's rows so report and task mutations stay linked. *)
  progress (Phase ("Inspecting", List.length rows));
  let observations =
    Scheduler.map ~jobs:opts.jobs
      ~finished:(fun (_, row) -> progress (Finished row.id))
      (fun (item, row) ->
        let result = capture (fun () -> plan item row) in
        (row, result))
      (List.combine selected rows)
  in
  let tasks =
    List.map2
      (fun row (observed, result) ->
        row.current <- observed.current;
        row.action <- observed.action;
        row.result <- observed.result;
        row.conditions <- observed.conditions;
        match result with
        | Error err ->
            fail report row err;
            None
        | Ok t -> Some { t with row })
      rows observations
    |> List.filter_map Fun.id
  in
  let by_id = Hashtbl.create 32 in
  List.iter (fun t -> Hashtbl.add by_id t.row.id t) tasks;
  let work stage =
    (* Refuse metadata overflow before touching any working tree. *)
    let candidate = Hashtbl.copy records in
    List.iter
      (fun t ->
        match t.row.action with
        | Clone | Advance -> Hashtbl.replace candidate t.next.id t.next
        | _ -> ())
      tasks;
    ignore
      (State.decode w
         (State.encode w (List.of_seq (Hashtbl.to_seq_values candidate))));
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
    if jobs <> [] then progress (Phase ("Downloading", List.length jobs));
    let started id =
      let t = Hashtbl.find by_id id in
      progress
        (Starting ((if t.row.action = Clone then "Cloning" else "Fetching"), id))
    in
    (match
       Scheduler.run ~started
         ~finished:(fun id -> progress (Finished id))
         ~jobs:opts.jobs jobs
     with
    | Ok () -> ()
    | Error (id, c, msg) ->
        let row = (Hashtbl.find by_id id).row in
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
      (* Target ignore validation for advances uses temporary storage.
         Keep those checks in the coordinator. *)
      progress (Phase ("Verifying", List.length tasks));
      let results =
        Scheduler.map ~jobs:opts.jobs
          ~finished:(fun t ->
            if t.row.action <> Advance then progress (Finished t.row.id))
          (fun t ->
            if t.row.action = Advance then None
            else Some (capture (fun () -> verify check t)))
          tasks
      in
      List.iter2
        (fun t result ->
          match
            match result with
            | Some r -> r
            | None ->
                let r = capture (fun () -> verify check t) in
                progress (Finished t.row.id);
                r
          with
          | Ok () -> ()
          | Error err -> fail report t.row err)
        tasks results);
    let pending = List.filter (fun t -> t.row.result = "pending") tasks in
    if report.errors = [] && pending <> [] then
      progress (Phase ("Applying", List.length pending));
    let apply t =
      progress (Starting ("Applying", t.row.id));
      check_inputs ();
      verify (distribution ()) t;
      (match t.pin.project.parent with
      | None -> ()
      | Some id ->
          let parent = Hashtbl.find by_id id in
          let parent_dir = actual parent in
          let s =
            Inventory.inspect root w
              (Hashtbl.find_opt records id)
              parent.pin.project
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
      t.row.result <- "completed";
      progress (Finished t.row.id)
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

let run ?(progress = ignore) ?profile opts =
  let root =
    match Workspace.discover (Sys.getcwd ()) with
    | None -> Fs.fail 700 "mess sync requires an initialized workspace"
    | Some root -> root
  in
  let guard =
    if opts.dry_run then Operation_lock.with_reader
    else Operation_lock.with_writer
  in
  guard root (fun () -> execute progress profile opts root)
