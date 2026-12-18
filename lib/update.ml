open Lockfile

type state = New | Updated | Unchanged | Removed | Preserved | Blocked

type change = {
  id : string;
  state : state;
  previous : Oid.t option;
  resolved : Oid.t option;
}

type report = {
  name : string;
  changes : change list;
  changed : bool;
  written : bool;
}

type options = {
  ids : string list;
  accept : (string * Oid.t) list;
  dry_run : bool;
}

type problem = { file : string; source : string; diagnostic : Diagnostic.t }

exception Invalid of problem list
exception Moved of string * change list

module Index = Map.Make (String)

let reject msg = Fs.fail 630 msg

let index key items =
  List.fold_left
    (fun map item ->
      let id = key item in
      if Index.mem id map then reject ("duplicate selection: " ^ id);
      Index.add id item map)
    Index.empty items

let plan_using opts (ws : Project.workspace) old prepare =
  let selected = index Fun.id opts.ids and accepted = index fst opts.accept in
  let all = Index.is_empty selected in
  let targets = index (fun (p : Project.project) -> p.id) ws.projects in
  let requested id = all || Index.mem id selected in
  let previous =
    match old with
    | None when not all -> reject "partial update requires manifest.lock"
    | None -> Index.empty
    | Some lock ->
        if (not all) && lock.workspace <> ws.name then
          reject "workspace name changed; run a full update";
        index (fun pin -> pin.project.id) lock.pins
  in
  Index.iter
    (fun id _ ->
      if not (Index.mem id targets) then reject ("unknown project: " ^ id))
    selected;
  Index.iter
    (fun id _ ->
      match (Index.find_opt id targets, Index.find_opt id previous) with
      | Some { revision = Project.Tag t; remote; _ }, Some pin
        when requested id
             && pin.project.revision = Tag t
             && pin.project.remote = remote ->
          ()
      | _ -> reject ("invalid moved tag selection: " ^ id))
    accepted;
  let changes = ref [] in
  Index.iter
    (fun id pin ->
      if not (Index.mem id targets) then (
        if not all then reject ("removed project " ^ id ^ "; run a full update");
        changes :=
          { id; state = Removed; previous = Some pin.oid; resolved = None }
          :: !changes))
    previous;
  (* Validate all retained pins before making any network requests. *)
  Index.iter
    (fun id project ->
      if not (requested id) then
        match Index.find_opt id previous with
        | Some pin
          when pin.project = project
               &&
               match project.revision with
               | Commit s -> s = Oid.to_string pin.oid
               | _ -> true ->
            ()
        | _ -> reject ("unselected pin missing or stale: " ^ id))
    targets;
  let resolve =
    prepare
      (Index.bindings targets
      |> List.filter_map (fun (id, p) -> if requested id then Some p else None)
      )
  in
  let pins =
    Index.bindings targets
    |> List.map (fun (id, (project : Project.project)) ->
        let old = Index.find_opt id previous in
        let before = Option.map (fun p -> p.oid) old in
        let oid =
          if requested id then resolve project else (Index.find id previous).oid
        in
        let moved =
          match (old, project.revision) with
          | Some p, Tag _ ->
              p.project.remote = project.remote
              && p.project.revision = project.revision
              && p.oid <> oid
          | _ -> false
        in
        let blocked =
          match Index.find_opt id accepted with
          | Some _ when not moved -> reject ("unused tag acceptance: " ^ id)
          | Some (_, expected) -> expected <> oid
          | None -> moved
        in
        let state =
          if blocked then Blocked
          else if not (requested id) then Preserved
          else
            match old with
            | None -> New
            | Some p when p.project = project && p.oid = oid -> Unchanged
            | _ -> Updated
        in
        changes :=
          { id; state; previous = before; resolved = Some oid } :: !changes;
        { project; oid })
  in
  let changes = List.sort (fun a b -> String.compare a.id b.id) !changes in
  if List.exists (fun c -> c.state = Blocked) changes then
    raise (Moved (ws.name, changes));
  ({ workspace = ws.name; object_format = Sha1; pins }, changes)

let plan opts ws old resolve = plan_using opts ws old (fun _ -> resolve)

let required file source = function
  | Ok v -> v
  | Error errors ->
      raise
        (Invalid
           (List.map (fun diagnostic -> { file; source; diagnostic }) errors))

let inputs file =
  let path = Filename.concat (Filename.dirname file) "manifest.lock" in
  if file = path || Filename.basename file = "manifest.lock" then
    reject "expected a manifest, not manifest.lock";
  let ms = Fs.snapshot ~limit:Lexer.max_bytes file in
  let source =
    match Fs.contents ms with
    | None -> Fs.fail 301 ("missing " ^ file)
    | Some s -> s
  in
  let ws, doc = required file source (Manifest.located source) in
  let ls = Fs.snapshot ~limit:Lockfile.max_bytes path in
  let old =
    Option.map (fun s -> required path s (Lockfile.decode s)) (Fs.contents ls)
  in
  (ms, ls, ws, doc, old)

let locked file =
  let ms, ls, ws, doc, old = inputs file in
  let lock =
    match old with None -> Fs.fail 610 "missing manifest.lock" | Some l -> l
  in
  let issues = Lockfile.check doc lock in
  (if issues <> [] then
     let problem file snap d primary =
       {
         file;
         source = Option.get (Fs.contents snap);
         diagnostic = { d with Diagnostic.primary };
       }
     in
     let problems =
       List.concat_map
         (fun (i : Lockfile.issue) ->
           List.filter_map Fun.id
             [
               Option.map (problem file ms i.diagnostic) i.manifest_span;
               Option.map
                 (problem
                    (Filename.concat (Filename.dirname file) "manifest.lock")
                    ls i.diagnostic)
                 i.lock_span;
             ])
         issues
     in
     raise (Invalid problems));
  Fs.verify ms;
  Fs.verify ls;
  (ms, ls, ws, lock.lock)

let run ?(jobs = 1) opts =
  let root =
    match Workspace.discover (Sys.getcwd ()) with
    | None -> Fs.fail 630 "mess update requires an initialized workspace"
    | Some root -> root
  in
  Operation_lock.with_writer root (fun () ->
      if
        Config.binding
          (Config.decode (Fs.read (Filename.concat root ".mess/config.sexp")))
        <> None
        || Fs.kind (Filename.concat root ".mess/overrides.sexp") <> None
      then Fs.fail 751 "cannot update an integration workspace";
      if Fs.kind (Filename.concat root ".mess/pending.sexp") <> None then
        Fs.fail 751 "interrupted checkout; run mess sync before updating";
      let ms, ls, ws, doc, old =
        inputs (Filename.concat root Config.manifest)
      in
      let lock, changes =
        let parent = Filename.concat root ".mess"
        and previous = Option.map (fun x -> x.lock) old in
        if jobs = 1 then Resolver.with_session parent (plan opts ws previous)
        else plan_using opts ws previous (Resolver.parallel ~jobs parent)
      in
      let data = Lockfile.encode lock in
      let candidate = required "manifest.lock" data (Lockfile.decode data) in
      if Lockfile.check doc candidate <> [] then
        Fs.fail 630 "candidate does not match manifest";
      let changed = Fs.contents ls <> Some data in
      let written = changed && not opts.dry_run in
      if written then Fs.replace ~inputs:[ ms ] ls data
      else (
        Fs.verify ms;
        Fs.verify ls);
      { name = ws.name; changes; changed; written })

let verify file =
  let _, _, ws, _ = locked file in
  ws

let ordered_pins (ws : Project.workspace) (lock : Lockfile.t) =
  let by_id = index (fun (pin : pin) -> pin.project.id) lock.pins in
  List.map
    (fun (p : Project.project) ->
      match Index.find_opt p.id by_id with
      | Some pin -> (p, pin.oid)
      | None -> Fs.fail 610 ("missing pin: " ^ p.id))
    ws.projects

let listing file =
  let _, _, ws, lock = locked file in
  (ws, ordered_pins ws lock)
