open Mess_core
open Project
open Json

let usage = "Usage: mess list [--manifest FILE] [--locked] [--json]"

let project (p, oid) =
  let kind, value =
    match p.revision with
    | Branch s -> ("branch", s)
    | Tag s -> ("tag", s)
    | Commit s -> ("commit", s)
  in
  Object
    [
      ("id", String p.id);
      ("path", String p.path);
      ("parent", Option.fold ~none:Null ~some:(fun s -> String s) p.parent);
      ("remote", String p.remote);
      ("selector", Object [ ("kind", String kind); ("value", String value) ]);
      ( "commit",
        Option.fold ~none:Null ~some:(fun o -> String (Oid.to_string o)) oid );
    ]

let run args =
  let json = List.mem "--json" args and locked = List.mem "--locked" args in
  let emit workspace projects errors =
    print_endline
      (encode
         (Object
            [
              ("schema", Int 1);
              ("command", String "list");
              ("success", Bool (errors = []));
              ("locked", Bool locked);
              ("workspace", workspace);
              ("object_format", if locked then String "sha1" else Null);
              ("projects", Array projects);
              ("errors", Array errors);
            ]))
  in
  let rec options file l j = function
    | [] -> Option.value ~default:"" file
    | "--manifest" :: p :: xs when file = None && p <> "" && p.[0] <> '-' ->
        options (Some p) l j xs
    | "--locked" :: xs when not l -> options file true j xs
    | "--json" :: xs when not j -> options file l true xs
    | _ -> Fs.fail 630 usage
  in
  let fail c m =
    if json then emit Null [] [ Locked.error c m ]
    else Printf.eprintf "error[E%03d]: %s\n" c m;
    match c with
    | 610 -> 1
    | 600 | 630 | 450 | 451 -> 2
    | 751 | 631 | 402 | 406 | 409 -> 3
    | 641 -> 5
    | _ -> 4
  in
  try
    let file =
      match options None false false args with
      | "" -> Workspace.manifest (Sys.getcwd ())
      | f -> f
    in
    let ws, rows =
      if locked then
        let ws, pins = Update.listing file in
        (ws, List.map (fun (p, o) -> (p, Some o)) pins)
      else
        let source =
          match Fs.contents (Fs.snapshot ~limit:Lexer.max_bytes file) with
          | Some s -> s
          | None -> Fs.fail 301 ("missing " ^ file)
        in
        match Manifest.parse source with
        | Ok ws -> (ws, List.map (fun p -> (p, None)) ws.projects)
        | Error ds ->
            raise
              (Update.Invalid
                 (List.map
                    (fun diagnostic -> Update.{ file; source; diagnostic })
                    ds))
    in
    if json then emit (String ws.name) (List.map project rows) []
    else (
      Printf.printf "Workspace: %s\nFormat:    %d\n\nPROJECT  PATH  COMMIT\n"
        ws.name ws.format;
      List.iter
        (function
          | p, Some oid ->
              Printf.printf "%s  %s  %s\n" p.id p.path (Oid.to_string oid)
          | _, None -> ())
        rows);
    0
  with
  | Update.Invalid issues ->
      if json then
        emit Null []
          (List.map
             (fun (i : Update.problem) ->
               let d = i.diagnostic in
               Locked.error ~location:(i.file, d.primary.start) d.code d.message)
             issues)
      else
        List.iter
          (fun (i : Update.problem) ->
            prerr_string
              (Diagnostic.render ~file:i.file ~source:i.source i.diagnostic))
          (List.take 20 issues);
      if
        List.exists (fun (i : Update.problem) -> i.diagnostic.code = 610) issues
      then 1
      else 2
  | Fs.Failure (c, m) -> fail c m
  | Sys_error m -> fail 300 m
  | Unix.Unix_error (e, _, p) -> fail 300 (p ^ ": " ^ Unix.error_message e)
