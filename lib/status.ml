type row = {
  id : string;
  path : string;
  implicit : bool;
  head : Oid.t option;
  installed : Oid.t option;
  locked : Oid.t option;
  branch : string option;
  relation : Relation.t;
  conditions : string list;
}

let clean r = r.conditions = [] && r.relation = Relation.Equal

let inspect ~jobs root w entries pins projects =
  let declared = Hashtbl.create 32 in
  List.iter
    (fun ((p : Project.project), _) -> Hashtbl.add declared p.path ())
    projects;
  let tracked = Ownership.index (Git.tracked root) in
  let records = Hashtbl.create 16 and targets = Hashtbl.create 16 in
  List.iter (fun (e : State.entry) -> Hashtbl.add records e.id e) entries;
  List.iter (fun (p : Lockfile.pin) -> Hashtbl.add targets p.project p.oid) pins;
  Scheduler.map ~jobs
    (fun ((p : Project.project), implicit) ->
      let record = Hashtbl.find_opt records p.id in
      let installed =
        Option.map (fun (e : State.entry) -> e.installed) record
      in
      let locked = Hashtbl.find_opt targets p in
      let base =
        {
          id = p.id;
          path = p.path;
          implicit;
          installed;
          locked;
          head = None;
          branch = None;
          relation = Relation.Unknown;
          conditions = [];
        }
      in
      let issue s = { base with conditions = [ s ] } in
      try
        Ownership.check_ancestors root (Hashtbl.mem declared) p.path;
        if tracked ".mess" <> None || tracked p.path <> None then
          issue "tracked-overlap"
        else
          match Inventory.inspect root w record p with
          | Missing -> issue "missing"
          | Present o ->
              let relation =
                Relation.compare (Filename.concat root p.path) o.head locked
              in
              let flag b s xs = if b then s :: xs else xs in
              let conditions =
                o.changes |> flag o.busy "busy"
                |> flag (o.branch <> None) "on-branch"
                |> flag (installed <> Some o.head) "head-changed"
              in
              {
                base with
                head = Some o.head;
                branch = o.branch;
                relation;
                conditions;
              }
      with Fs.Failure (((711 | 712 | 713 | 714 | 715) as code), msg) ->
        issue
          (match code with
          | 711 when String.starts_with ~prefix:"unmanaged" msg -> "unmanaged"
          | 711 -> "unsafe-path"
          | 712 when String.starts_with ~prefix:"missing" msg ->
              "marker-mismatch"
          | 713 -> "ownership-mismatch"
          | 715 -> "unreadable-head"
          | _ -> "unsupported-layout"))
    projects

type report = {
  workspace : string;
  lockfile : string;
  rows : row list;
  warnings : string list;
  errors : (int * string) list;
}

let synchronized r =
  r.lockfile = "valid" && r.warnings = [] && r.errors = []
  && List.for_all clean r.rows

let lock root (doc : Project.document) =
  match
    Fs.contents
      (Fs.snapshot ~limit:Lockfile.max_bytes
         (Filename.concat root "manifest.lock"))
  with
  | None -> ("missing", [], [])
  | Some data -> (
      match Lockfile.decode data with
      | Error ds ->
          ( "invalid",
            [],
            List.map (fun (d : Diagnostic.t) -> (d.code, d.message)) ds )
      | Ok l ->
          let issues = Lockfile.check doc l in
          ( (if issues = [] then "valid" else "stale"),
            (if l.lock.workspace = doc.name then l.lock.pins else []),
            [] ))

let run ?profile ?(jobs = 1) ids =
  let root =
    match Workspace.discover (Sys.getcwd ()) with
    | Some r -> r
    | None -> Fs.fail 700 "mess status requires an initialized workspace"
  in
  Operation_lock.with_reader root (fun () ->
      let read name =
        match
          Fs.contents
            (Fs.snapshot ~limit:Lexer.max_bytes (Filename.concat root name))
        with
        | Some s -> s
        | None -> Fs.fail 301 ("missing " ^ name)
      in
      let cfg = Config.decode (read ".mess/config.sexp") in
      let w = Config.uuid cfg in
      let ws, doc =
        match Manifest.located (read Config.manifest) with
        | Ok v -> v
        | Error (d :: _) -> Fs.fail 700 d.message
        | Error [] -> Fs.fail 700 "invalid manifest"
      in
      let lockfile, pins, errors = lock root doc in
      let ws, pins =
        if
          Config.binding cfg = None
          && Fs.kind (Filename.concat root ".mess/overrides.sexp") = None
        then (ws, pins)
        else
          let _, _, base, l =
            try Update.locked (Filename.concat root Config.manifest)
            with Update.Invalid _ ->
              Fs.fail 450 "invalid integration baseline"
          in
          let ws, l, _ = Overrides.effective root cfg base l in
          (ws, l.pins)
      in
      let ids = Selection.resolve ws.profiles profile ids in
      let selected = Selection.projects ids ws.projects in
      let _, entries = State.load root w in
      let declared = Hashtbl.create 16 in
      List.iter
        (fun (p : Project.project) -> Hashtbl.add declared p.id ())
        ws.projects;
      let orphans =
        List.filter_map
          (fun (e : State.entry) ->
            if Hashtbl.mem declared e.id then None
            else Some ("orphan: " ^ e.id ^ " (" ^ e.path ^ ")"))
          entries
      in
      let warnings =
        match Pending.load root w with
        | None -> orphans
        | Some p ->
            Printf.sprintf "pending %s: %s -> %s" p.entry.id
              (match p.previous with
              | None -> "clone"
              | Some v -> Oid.to_string v)
              (Oid.to_string p.entry.installed)
            :: orphans
      in
      let rows =
        inspect ~jobs root w entries pins selected
        |> List.sort (fun a b -> String.compare a.id b.id)
      in
      {
        workspace = ws.name;
        lockfile;
        rows;
        warnings = List.sort String.compare warnings;
        errors;
      })
