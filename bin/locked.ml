open Mess_core
open Update
open Json

let state = function
  | New -> "new"
  | Updated -> "updated"
  | Removed -> "removed"
  | Blocked -> "blocked"
  | Preserved -> "preserved"
  | Unchanged -> "unchanged"

let oid = function Some id -> String (Oid.to_string id) | None -> Null

let change c =
  Object
    [
      ("id", String c.id);
      ("state", String (state c.state));
      ("previous", oid c.previous);
      ("resolved", oid c.resolved);
    ]

let error ?location code message =
  let loc =
    match location with
    | None -> []
    | Some (file, (p : Span.point)) ->
        [
          ("file", String file); ("line", Int p.line); ("column", Int p.column);
        ]
  in
  Object
    ([
       ("code", String (Printf.sprintf "E%03d" code));
       ("message", String message);
     ]
    @ loc)

let invalid msg = Fs.fail 630 msg

let options args =
  let rec loop opts json = function
    | [] -> opts
    | "--json" :: xs when not json -> loop opts true xs
    | "--dry-run" :: xs when not opts.dry_run ->
        loop { opts with dry_run = true } json xs
    | "--accept-moved-tag" :: value :: xs -> (
        match String.split_on_char '=' value with
        | [ id; s ] when id <> "" -> (
            match Oid.parse s with
            | None -> invalid "expected full lowercase commit ID"
            | Some oid ->
                loop { opts with accept = (id, oid) :: opts.accept } json xs)
        | _ -> invalid "expected ID=OID")
    | id :: _ when String.starts_with ~prefix:"-" id ->
        invalid ("invalid or repeated option: " ^ id)
    | id :: xs -> loop { opts with ids = id :: opts.ids } json xs
  in
  loop { ids = []; accept = []; dry_run = false } false args

let validation_path args =
  let rec loop file locked json = function
    | [] when locked -> (
        match file with
        | Some path -> path
        | None -> Workspace.manifest (Sys.getcwd ()))
    | "--locked" :: xs when not locked -> loop file true json xs
    | "--json" :: xs when not json -> loop file locked true xs
    | "--manifest" :: p :: xs
      when file = None && p <> "" && not (String.starts_with ~prefix:"-" p) ->
        loop (Some p) locked json xs
    | _ -> invalid "usage: mess validate --locked [--manifest FILE] [--json]"
  in
  loop None false false args

let describe c =
  let show = function None -> "-" | Some id -> Oid.to_string id in
  Printf.sprintf "%s  %s  %s -> %s" c.id (state c.state) (show c.previous)
    (show c.resolved)

let run command args =
  let json = List.mem "--json" args and dry = List.mem "--dry-run" args in
  let emit ?name ?(changes = []) ?(changed = Null) ?(written = Bool false)
      ?(count = Null) errors =
    let fields =
      if command = "update" then
        [
          ("dry_run", Bool dry);
          ("changed", changed);
          ("written", written);
          ("projects", Array (List.map change changes));
        ]
      else [ ("locked", Bool true); ("projects", count); ("pins", count) ]
    in
    let workspace = match name with None -> Null | Some n -> String n in
    print_endline
      (encode
         (Object
            ([
               ("schema", Int 1);
               ("command", String command);
               ("workspace", workspace);
               ("success", Bool (errors = []));
             ]
            @ fields
            @ [ ("errors", Array errors) ])))
  in
  let fail code msg =
    if json then
      emit ~written:(if code = 640 then Null else Bool false) [ error code msg ]
    else Printf.eprintf "error[E%03d]: %s\n" code msg;
    match code with
    | 610 -> 1
    | 600 | 630 | 450 | 451 -> 2
    | 751 | 631 | 402 | 406 | 409 -> 3
    | 641 -> 5
    | _ -> 4
  in
  try
    if List.mem "--help" args && not json then (
      print_endline
        (if command = "update" then
           "Usage: mess update [--jobs N | -j N] [--dry-run] [--json] \
            [--accept-moved-tag ID=OID] [PROJECT ...]"
         else "Usage: mess validate --locked [--manifest FILE] [--json]");
      0)
    else if command = "validate" then (
      let ws = verify (validation_path args) in
      let n = List.length ws.projects in
      if json then emit ~name:ws.name ~count:(Int n) []
      else
        Printf.printf
          "Manifest valid. %d project%s.\n\
           Lockfile valid. %d pinned revision%s.\n"
          n
          (if n = 1 then "" else "s")
          n
          (if n = 1 then "" else "s");
      0)
    else
      let jobs, args = Jobs.parse ~code:630 ~default:1 args in
      let r = Update.run ~jobs (options args) in
      if json then
        emit ~name:r.name ~changes:r.changes ~changed:(Bool r.changed)
          ~written:(Bool r.written) []
      else (
        Printf.printf "Updating %s...\n" r.name;
        List.iter (fun c -> print_endline (describe c)) r.changes;
        print_endline
          (if r.written then "Updated manifest.lock."
           else if r.changed then "Dry run. No changes written."
           else "All projects are up to date."));
      0
  with
  | Invalid problems ->
      if json then
        emit
          (List.map
             (fun p ->
               let d = p.diagnostic in
               error ~location:(p.file, d.primary.start) d.code d.message)
             problems)
      else
        List.iter
          (fun p ->
            prerr_string
              (Diagnostic.render ~file:p.file ~source:p.source p.diagnostic))
          (List.take 20 problems);
      if List.exists (fun p -> p.diagnostic.code = 610) problems then 1 else 2
  | Moved (name, changes) ->
      let blocked = List.filter (fun c -> c.state = Blocked) changes in
      let msg c =
        "release tag moved: " ^ describe c
        ^ "; review before using --accept-moved-tag " ^ c.id ^ "=OID"
      in
      if json then
        emit ~name ~changes ~changed:(Bool true)
          (List.map (fun c -> error 621 (msg c)) blocked)
      else
        List.iter (fun c -> Printf.eprintf "error[E621]: %s\n" (msg c)) blocked;
      3
  | Fs.Failure (code, msg) -> fail code msg
  | Sys_error msg -> fail 300 msg
  | Unix.Unix_error (e, op, path) ->
      fail 300 (Printf.sprintf "%s %s: %s" op path (Unix.error_message e))
  | End_of_file -> fail 300 "unexpected EOF"
  | Sys.Break -> fail 504 "operation interrupted"
