type occupancy = Clear | Occupied | Blocked of string

module Paths = Set.Make (String)

let index paths =
  let tracked = Paths.of_list paths in
  let rec ancestor p =
    if Paths.mem p tracked then Some p
    else
      let parent = Filename.dirname p in
      if parent = "." || parent = p then None else ancestor parent
  in
  fun path ->
    match ancestor path with
    | Some p -> Some p
    | None -> (
        let prefix = path ^ "/" in
        match
          Paths.find_first_opt (fun p -> String.compare p prefix >= 0) tracked
        with
        | Some p when String.starts_with ~prefix p -> Some p
        | _ -> None)

let conflict = index

let inspect root path =
  let rec walk base = function
    | [] -> Clear
    | part :: rest -> (
        let p = Filename.concat base part in
        match Fs.kind p with
        | None -> Clear
        | Some Unix.S_LNK -> Blocked ("symlink at " ^ p)
        | Some Unix.S_DIR when rest <> [] -> walk p rest
        | Some Unix.S_DIR ->
            let dh = Unix.opendir p in
            Fun.protect
              ~finally:(fun () -> Unix.closedir dh)
              (fun () ->
                let rec next () =
                  match Unix.readdir dh with
                  | "." | ".." -> next ()
                  | _ -> Occupied
                  | exception End_of_file -> Clear
                in
                next ())
        | Some Unix.S_REG when rest = [] -> Occupied
        | _ -> Blocked ("unsafe path component at " ^ p))
  in
  walk root (String.split_on_char '/' path)

let check root (doc : Project.document) =
  let lookup = index (Git.tracked root) in
  if Option.is_some (lookup ".mess") then
    Fs.fail 407 "distribution tracks reserved .mess metadata";
  let errors = ref [] and warnings = ref [] in
  List.iter
    (fun (d : Project.declaration) ->
      let p = d.project in
      let error reason =
        errors :=
          Diagnostic.make ~hint:"keep distribution files outside project paths"
            401 d.path_span
            ("conflicting ownership for " ^ p.id ^ ": " ^ reason)
          :: !errors
      in
      let warn code msg =
        warnings :=
          Printf.sprintf "warning[W%d]: %s (%s): %s" code p.id p.path msg
          :: !warnings
      in
      match lookup p.path with
      | Some file -> error ("distribution tracks " ^ String.escaped file)
      | None -> (
          match inspect root p.path with
          | Blocked why -> error why
          | state ->
              if state = Occupied then
                warn 401 "occupied path preserved without adoption";
              if not (Git.ignored root p.path) then
                warn 402 "missing project ignore rule"))
    doc.declarations;
  if !errors = [] then Ok (List.rev !warnings) else Error (List.rev !errors)

(* An intermediate directory may be a declared parent, never an
     unrelated Git checkout or a second workspace. Inspect top-down. *)
let check_ancestors root declared relative =
  let path = Filename.concat in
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
