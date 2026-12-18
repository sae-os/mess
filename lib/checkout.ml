let verify dir workspace (e : State.entry) =
  let filters = Inventory.layout dir e.remote in
  State.check_marker dir workspace e;
  let s = Inventory.observe ~filters dir in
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

(* Only the nearest managed boundary belongs to this parent. *)
let child_index paths =
  let known = Hashtbl.create 32 and children = Hashtbl.create 32 in
  List.iter (fun path -> Hashtbl.replace known path ()) paths;
  Hashtbl.iter
    (fun path () ->
      let rec walk parent =
        if parent = "." then ()
        else if Hashtbl.mem known parent then
          let n = String.length parent + 1 in
          Hashtbl.add children parent
            (String.sub path n (String.length path - n))
        else walk (Filename.dirname parent)
      in
      walk (Filename.dirname path))
    known;
  fun path -> List.sort String.compare (Hashtbl.find_all children path)

let check_children dir tracked children =
  let lookup = Ownership.index tracked in
  List.iter
    (fun path ->
      (match lookup path with
      | Some file -> Fs.fail 740 ("parent claims " ^ String.escaped file)
      | None -> ());
      (match Ownership.inspect dir path with
      | Blocked msg -> Fs.fail 741 msg
      | _ -> ());
      if not (Git.ignored dir path) then
        Fs.fail 742 ("parent must ignore " ^ path ^ "/"))
    children

(* Evaluate target ignore rules in an isolated tree without moving HEAD.
   Only read the relevant .gitignore blobs, never execute target files. *)
let target_ignores root dir oid files children =
  Fs.temporary (Filename.concat root ".mess") (fun tmp ->
      ignore (Git.local tmp [ "init"; "--quiet" ]);
      let rec write path =
        let filename = Filename.concat path ".gitignore" in
        let filename = if path = "." then ".gitignore" else filename in
        (if
           List.mem filename files
           && Fs.kind (Filename.concat tmp filename) = None
         then
           let blob =
             Git.local dir
               [ "cat-file"; "blob"; Oid.to_string oid ^ ":" ^ filename ]
           in
           Fs.write (destination tmp filename) blob);
        if path <> "." then write (Filename.dirname path)
      in
      List.iter (fun c -> write (Filename.dirname c)) children;
      check_children tmp files children)

let check_tree ~root ~dir ~target ~children ~simulate =
  if children <> [] then check_children dir (Git.tracked dir) children;
  match target with
  | None -> ()
  | Some oid ->
      let files = Git.tree dir oid in
      let lookup = Ownership.index files in
      List.iter
        (fun c ->
          match lookup c with
          | Some p -> Fs.fail 740 ("target tree claims " ^ String.escaped p)
          | None -> ())
        children;
      let ignored =
        Git.local dir
          [ "ls-files"; "--others"; "--ignored"; "--exclude-standard"; "-z" ]
      in
      String.split_on_char '\000' ignored
      |> List.iter (fun file ->
          if file <> "" then
            let path =
              if String.ends_with ~suffix:"/" file then
                String.sub file 0 (String.length file - 1)
              else file
            in
            if Option.is_some (lookup path) then
              Fs.fail 723
                ("target would overwrite ignored content at "
               ^ String.escaped path));
      if children <> [] && not simulate then
        target_ignores root dir oid files children
