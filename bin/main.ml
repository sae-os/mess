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
  "Usage: mess (list|validate) [--manifest FILE]\n\
  \       mess --help | --version"

let main = function
  | [] | [ "--help" ] ->
      print_endline usage;
      0
  | [ "--version" ] ->
      print_endline "mess 0.1.0";
      0
  | [ (("list" | "validate") as cmd); "--help" ] ->
      Printf.printf "Usage: mess %s [--manifest FILE]\n" cmd;
      0
  | [ (("list" | "validate") as cmd) ] -> run cmd "manifest.sexp"
  | [ (("list" | "validate") as cmd); "--manifest"; file ]
    when file <> "" && not (String.starts_with ~prefix:"-" file) ->
      run cmd file
  | _ ->
      prerr_endline usage;
      2

let () = exit (main (List.tl (Array.to_list Sys.argv)))
