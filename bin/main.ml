open Mess_core
open Project

let count n = Printf.sprintf "%d project%s" n (if n = 1 then "" else "s")

let revision = function
  | Branch s -> "branch:" ^ s
  | Tag s -> "tag:" ^ s
  | Commit s -> "commit:" ^ s

let list (ws : workspace) =
  Printf.printf "Workspace: %s\nFormat:    %d\n\n" ws.name ws.format;
  let width title field =
    List.fold_left
      (fun w p -> max w (String.length (field p)))
      (String.length title) ws.projects
  in
  let id = width "PROJECT" (fun p -> p.id)
  and path = width "PATH" (fun p -> p.path) in
  let row = Printf.printf "%-*s  %-*s  %s\n" in
  row id "PROJECT" path "PATH" "REVISION";
  List.iter (fun p -> row id p.id path p.path (revision p.revision)) ws.projects;
  Printf.printf "\n%s\n" (count (List.length ws.projects))

let read file =
  In_channel.with_open_bin file (fun ic ->
      let b = Buffer.create 4096 and chunk = Bytes.create 8192 in
      let rec loop () =
        let length =
          min (Bytes.length chunk) (Lexer.max_bytes + 1 - Buffer.length b)
        in
        match In_channel.input ic chunk 0 length with
        | 0 -> Buffer.contents b
        | n ->
            Buffer.add_subbytes b chunk 0 n;
            loop ()
      in
      loop ())

let run command file =
  match read file with
  | exception Sys_error msg ->
      Printf.eprintf "error[E300]: %s\n" msg;
      4
  | source -> (
      match Manifest.parse source with
      | Ok ws ->
          if command = "list" then list ws
          else
            Printf.printf "Manifest valid. %s.\n"
              (count (List.length ws.projects));
          0
      | Error errors ->
          List.iter
            (fun d -> prerr_string (Diagnostic.render ~file ~source d))
            (List.take 20 errors);
          if List.length errors > 20 then
            prerr_endline "Further errors omitted.";
          2)

let usage =
  "Usage: mess status [--jobs N | -j N] [--check] [--json] [--profile NAME | \
   PROJECT ...]\n\
  \       mess sync [--dry-run] [--offline] [--jobs N] [-v | -q] [--json] \
   [--profile NAME | PROJECT ...]\n\
  \       mess list [--manifest FILE] [--locked] [--json]\n\
  \       mess validate [--manifest FILE] [--locked [--json]]\n\
  \       mess update [--jobs N | -j N] [--dry-run] [--json] \
   [--accept-moved-tag ID=OID] [PROJECT ...]\n\
  \       mess init [--ref REF | --commit OID [--overrides FILE]] [REPOSITORY \
   [DIR]]\n\
  \       mess --help | --version"

let init args =
  let commit, args =
    match args with
    | "--commit" :: s :: xs -> (
        match Oid.parse s with
        | None -> Fs.fail 400 usage
        | Some id -> (Some id, xs))
    | _ -> (None, args)
  in
  let overrides, args =
    match args with
    | "--overrides" :: f :: xs when commit <> None -> (Some f, xs)
    | _ -> (None, args)
  in
  let reference, args =
    match args with "--ref" :: r :: xs -> (Some r, xs) | _ -> (None, args)
  in
  let report =
    match args with
    | [] when reference = None && commit = None -> Workspace.init None
    | [ repo ] -> Workspace.init ?overrides ?commit ?reference (Some repo)
    | [ repo; dest ] ->
        Workspace.init ?overrides ?commit ?reference ~destination:dest
          (Some repo)
    | _ -> Fs.fail 400 usage
  in
  List.iter prerr_endline report.warnings;
  Printf.printf
    "Initialized %s workspace.\n\n\
    \  Directory    %s\n\
    \  Manifest     manifest.sexp\n\
    \  Revision     %s\n\
    \  Branch       %s\n\
    \  Projects     %d\n\n\
     Workspace ready.\n"
    report.workspace.name report.root
    (String.sub report.revision 0 7)
    (Option.value report.branch ~default:"(detached)")
    (List.length report.workspace.projects);
  0

let main = function
  | "status" :: args -> Status_cli.run args
  | "sync" :: args -> Sync_cli.run args
  | "update" :: args -> Locked.run "update" args
  | "validate" :: args when List.mem "--locked" args || List.mem "--json" args
    ->
      Locked.run "validate" args
  | [] | [ "--help" ] | [ "init"; "--help" ] ->
      print_endline usage;
      0
  | [ "--version" ] ->
      print_endline "mess 0.2.0";
      0
  | "init" :: args -> init args
  | [ "validate"; "--help" ] ->
      print_endline usage;
      0
  | [ "list"; "--help" ] ->
      print_endline Listing.usage;
      0
  | "list" :: args when List.mem "--json" args || List.mem "--locked" args ->
      Listing.run args
  | [ (("list" | "validate") as cmd) ] ->
      run cmd (Workspace.manifest (Sys.getcwd ()))
  | [ (("list" | "validate") as cmd); "--manifest"; file ]
    when file <> "" && not (String.starts_with ~prefix:"-" file) ->
      run cmd file
  | _ ->
      prerr_endline usage;
      2

let failure code message =
  Printf.eprintf "error[E%03d]: %s\n" code message;
  match code with
  | 400 | 450 | 451 | 500 -> 2
  | 403 -> 5
  | 401 | 402 | 404 | 405 | 406 | 407 | 408 | 409 -> 3
  | _ -> 4

let () =
  let cancel _ = raise Sys.Break in
  List.iter
    (fun s -> Sys.set_signal s (Sys.Signal_handle cancel))
    [ Sys.sigint; Sys.sigterm ];
  exit
    (try main (List.tl (Array.to_list Sys.argv)) with
    | Workspace.Invalid (source, errors) ->
        List.iter
          (fun d ->
            prerr_string (Diagnostic.render ~file:Config.manifest ~source d))
          (List.take 20 errors);
        if List.exists (fun (e : Diagnostic.t) -> e.code = 401) errors then 3
        else 2
    | Fs.Failure (code, message) -> failure code message
    | Unix.Unix_error (e, op, path) ->
        failure 300 (Printf.sprintf "%s %s: %s" op path (Unix.error_message e))
    | Sys_error msg -> failure 300 msg
    | End_of_file -> failure 300 "unexpected end of input"
    | Sys.Break -> failure 504 "initialization interrupted")
