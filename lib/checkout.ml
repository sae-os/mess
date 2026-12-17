let verify dir workspace (e : State.entry) =
  Inventory.verify_layout dir e.remote;
  State.check_marker dir workspace e;
  let s = Inventory.observe dir in
  if s.head <> e.installed || s.branch <> None || s.dirty || s.busy then
    Fs.fail 732 "checkout verification failed"

let stage dir workspace (e : State.entry) =
  let source = Git.source e.remote in
  Git.clone_full source dir;
  Inventory.verify_layout dir e.remote;
  Git.ensure_commit ~offline:false dir source e.installed;
  ignore (Git.tree dir e.installed);
  Git.detach dir e.installed;
  let marker = Filename.concat dir ".git/mess.sexp" in
  Fs.replace ~private_file:true ~inputs:[]
    (Fs.snapshot ~limit:262144 marker)
    (State.marker workspace e);
  verify dir workspace e

let destination root path =
  let rec create base = function
    | [] -> Fs.fail 711 "invalid destination"
    | [ leaf ] -> Filename.concat base leaf
    | part :: rest ->
        let next = Filename.concat base part in
        (match Fs.kind next with
        | None -> Unix.mkdir next 0o755
        | Some Unix.S_DIR -> ()
        | _ -> Fs.fail 711 ("unsafe ancestor " ^ next));
        create next rest
  in
  if not (Validate.valid_path path) then Fs.fail 711 "unsafe path";
  create root (String.split_on_char '/' path)

let advance dir workspace (e : State.entry) =
  Git.detach dir e.installed;
  verify dir workspace e
