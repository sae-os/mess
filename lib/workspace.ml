let ( / ) = Filename.concat

let discover cwd =
  let rec walk root =
    let dir = root / ".mess" in
    match Fs.kind dir with
    | None ->
        let parent = Filename.dirname root in
        if parent = root then None else walk parent
    | Some Unix.S_DIR ->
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
