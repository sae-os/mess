open Mess_core
open Status

let usage = "Usage: mess status [--check] [PROJECT ...]"
let short = function None -> "-" | Some v -> String.sub (Oid.to_string v) 0 7

let detail r =
  let states =
    match r.relation with
    | Equal -> []
    | Unknown when r.head = None -> []
    | Unknown -> [ "unknown" ]
    | Ahead a -> [ Printf.sprintf "ahead %d" a ]
    | Behind b -> [ Printf.sprintf "behind %d" b ]
    | Diverged (a, b) -> [ Printf.sprintf "diverged +%d/-%d" a b ]
  in
  match states @ r.conditions with
  | [] -> "synchronized"
  | xs -> String.concat ", " xs

let attention r = List.length (List.filter (fun x -> not (clean x)) r.rows)

let human r =
  Printf.printf "Workspace: %s\nLockfile:  %s\n" r.workspace r.lockfile;
  List.iter (Printf.printf "Warning: %s\n") r.warnings;
  print_endline "\nPROJECT          HEAD     LOCKED   BRANCH       STATUS";
  List.iter
    (fun x ->
      Printf.printf "%-16s %-8s %-8s %-12s %s\n"
        (x.id ^ if x.implicit then "*" else "")
        (short x.head) (short x.locked)
        (Option.value x.branch
           ~default:(if x.head = None then "-" else "detached"))
        (detail x))
    r.rows;
  if List.exists (fun x -> x.implicit) r.rows then
    print_endline "* required ancestor";
  let n = List.length r.rows and a = attention r in
  Printf.printf "\n%d project%s, %d require%s attention\n" n
    (if n = 1 then "" else "s")
    a
    (if a = 1 then "s" else "")

let exit_code = function
  | 400 | 450 | 451 | 600 | 700 | 750 | 751 -> 2
  | 406 | 409 | 631 -> 3
  | 641 -> 5
  | _ -> 4

let error (n, msg) = Printf.eprintf "error[E%03d]: %s\n" n msg

let run args =
  if args = [ "--help" ] then (
    print_endline usage;
    0)
  else
    let check = List.mem "--check" args in
    let ids = List.filter (( <> ) "--check") args in
    let fail n msg =
      error (n, msg);
      exit_code n
    in
    try
      if
        List.length args > List.length ids + 1
        || not (List.for_all Validate.valid_id ids)
      then Fs.fail 700 usage;
      let r = Status.run ids in
      human r;
      List.iter error r.errors;
      if r.errors <> [] then 2
      else if check && not (synchronized r) then 1
      else 0
    with
    | Fs.Failure (n, msg) -> fail n msg
    | Unix.Unix_error (e, op, path) ->
        fail 300 (op ^ " " ^ path ^ ": " ^ Unix.error_message e)
    | Sys_error msg -> fail 300 msg
    | End_of_file -> fail 300 "unexpected end of input"
    | Sys.Break -> fail 504 "inspection interrupted"
