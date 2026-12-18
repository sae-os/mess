let ( / ) = Filename.concat

let discover cwd =
  let rec walk root =
    let dir = root / ".mess" in
    match Fs.kind dir with
    | None ->
        let parent = Filename.dirname root in
        if parent = root then None else walk parent
    | Some Unix.S_DIR ->
        if String.starts_with ~prefix:".mess-init-" (Filename.basename root)
        then Fs.fail 409 "incomplete staging workspace";
        let config = dir / "config.sexp" in
        if Fs.kind config <> Some Unix.S_REG then
          Fs.fail 450 "missing or unsafe .mess/config.sexp";
        ignore (Config.decode (Fs.read config));
        Some root
    | _ -> Fs.fail 450 "unsafe .mess directory"
  in
  walk (Unix.realpath cwd)

let manifest cwd =
  match discover cwd with
  | None -> Config.manifest
  | Some root -> (
      let path = root / Config.manifest in
      match Fs.kind path with
      | Some Unix.S_REG | None -> path
      | _ -> Fs.fail 406 "unsafe workspace manifest")

type report = {
  root : string;
  revision : string;
  branch : string option;
  workspace : Project.workspace;
  warnings : string list;
}

exception Invalid of string * Diagnostic.t list

let prepare ?overrides root =
  let revision, branch = Git.inspect root in
  if Fs.kind (root / ".mess") <> None then
    Fs.fail 402 "workspace metadata already exists";
  let file = root / Config.manifest in
  (match Fs.kind file with
  | None -> Fs.fail 301 "missing manifest.sexp"
  | Some Unix.S_REG -> ()
  | _ -> Fs.fail 406 "manifest.sexp must be a regular file");
  let source = Fs.read file in
  let require = function
    | Ok v -> v
    | Error errors -> raise (Invalid (source, errors))
  in
  let workspace, doc = require (Manifest.located source) in
  let warnings = require (Ownership.check root doc) in
  Fs.temporary root (fun tmp ->
      let config = Config.create () in
      let config =
        match overrides with
        | None -> config
        | Some raw ->
            let lock =
              match
                Fs.contents
                  (Fs.snapshot ~limit:Lockfile.max_bytes (root / "manifest.lock"))
              with
              | Some data -> (
                  match Lockfile.decode data with
                  | Ok l when Lockfile.check doc l = [] -> l.lock
                  | _ -> Fs.fail 450 "invalid override baseline")
              | None -> Fs.fail 450 "missing override baseline"
            in
            ignore (Overrides.apply raw workspace lock);
            Fs.write (tmp / "overrides.sexp") raw;
            Config.bind config
              (Overrides.fingerprint (Config.uuid config) lock raw)
      in
      Fs.write (tmp / "config.sexp") (Config.encode config);
      Git.exclude_metadata root;
      Fs.publish tmp (root / ".mess"));
  { root; revision; branch; workspace; warnings }

let outside parent =
  if Option.is_some (discover parent) then
    Fs.fail 408 "cannot initialize inside a MESS workspace"

let destination url explicit =
  let base = Filename.basename url in
  let path =
    match explicit with
    | Some p -> p
    | None ->
        if Filename.check_suffix base ".git" then
          Filename.chop_suffix base ".git"
        else base
  in
  let name = Filename.basename path in
  if
    path = ""
    || List.mem (String.lowercase_ascii name) [ "."; ".."; ".git"; ".mess" ]
    || String.starts_with ~prefix:".mess-init-" name
    || String.exists (fun c -> c < ' ' || c = '\127') name
    || explicit = None
       && (String.starts_with ~prefix:"-" name || String.contains name '\\')
  then Fs.fail 400 "unsafe destination name";
  let parent = Unix.realpath (Filename.dirname path) in
  outside parent;
  let dest = parent / name in
  if Fs.kind dest <> None then
    Fs.fail 402
      "destination exists; choose a new directory or run mess init inside an \
       existing clone";
  (parent, dest)

let init ?overrides ?commit ?reference ?destination:explicit repository =
  let overrides =
    match (overrides, commit) with
    | None, _ -> None
    | Some file, Some _ -> (
        match Fs.contents (Fs.snapshot ~limit:Lockfile.max_bytes file) with
        | Some raw -> Some raw
        | None -> Fs.fail 301 "missing overrides file")
    | _ -> Fs.fail 400 "--overrides requires --commit"
  in
  let cwd = Sys.getcwd () in
  if commit <> None && (reference <> None || repository = None) then
    Fs.fail 400 "expected --commit OID REPOSITORY";
  match repository with
  | None ->
      if String.starts_with ~prefix:".mess-init-" (Filename.basename cwd) then
        Fs.fail 409 "cannot adopt a staging directory";
      if reference <> None || explicit <> None then
        Fs.fail 400 "expected repository";
      if Fs.kind (cwd / ".mess") <> None then
        Fs.fail 402 "workspace metadata already exists";
      outside (Filename.dirname cwd);
      Git.available ();
      ignore (Git.inspect cwd);
      Fs.guard (cwd / ".git/mess-init.lock") (fun () -> prepare cwd)
  | Some url ->
      let source = Git.source url in
      let parent, dest = destination url explicit in
      Git.available ();
      let lock =
        parent / (".mess-lock-" ^ Digest.to_hex (Digest.string dest))
      in
      Fs.guard lock (fun () ->
          Fs.temporary parent (fun stage ->
              (match commit with
              | None -> Git.clone source ~reference stage
              | Some oid ->
                  Git.clone_full source stage;
                  Git.ensure_commit ~offline:false stage source oid;
                  Git.detach stage oid;
                  if Git.inspect stage <> (Oid.to_string oid, None) then
                    Fs.fail 503 "wrong distribution commit");
              let report = prepare ?overrides stage in
              outside parent;
              Fs.publish stage dest;
              { report with root = dest }))
