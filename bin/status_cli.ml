open Mess_core
open Status

let usage =
  "Usage: mess status [--jobs N | -j N] [--check] [--json] [--profile NAME | \
   PROJECT ...]"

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

open Json

let strings xs = Array (List.map (fun x -> String x) xs)
let oid = function None -> Null | Some x -> String (Oid.to_string x)

let project x =
  let rel, a, b =
    match x.relation with
    | Equal -> ("equal", Int 0, Int 0)
    | Ahead n -> ("ahead", Int n, Int 0)
    | Behind n -> ("behind", Int 0, Int n)
    | Diverged (a, b) -> ("diverged", Int a, Int b)
    | Unknown -> ("unknown", Null, Null)
  in
  Object
    [
      ("id", String x.id);
      ("path", String x.path);
      ("implicit", Bool x.implicit);
      ("head", oid x.head);
      ("locked", oid x.locked);
      ("installed", oid x.installed);
      ("branch", match x.branch with None -> Null | Some s -> String s);
      ("relation", String rel);
      ("ahead", a);
      ("behind", b);
      ("conditions", strings x.conditions);
    ]

let emit r =
  let diagnostic (n, msg) =
    Object
      [ ("code", String (Printf.sprintf "E%03d" n)); ("message", String msg) ]
  in
  Object
    [
      ("schema", Int 1);
      ("command", String "status");
      ("workspace", if r.workspace = "" then Null else String r.workspace);
      ("success", Bool (r.errors = []));
      ("synchronized", Bool (synchronized r));
      ("lockfile", String r.lockfile);
      ("conditions", strings r.warnings);
      ("total", Int (List.length r.rows));
      ("attention", Int (attention r));
      ("projects", Array (List.map project r.rows));
      ("errors", Array (List.map diagnostic r.errors));
    ]
  |> encode |> print_endline

let run args =
  if args = [ "--help" ] then (
    print_endline usage;
    0)
  else
    let json = List.mem "--json" args in
    let filtered = List.filter (( <> ) "--json") args in
    let duplicate = List.length args > List.length filtered + 1 in
    let args = filtered in
    let fail n msg =
      if json then
        emit
          {
            workspace = "";
            rows = [];
            warnings = [];
            errors = [ (n, msg) ];
            lockfile = "unknown";
          }
      else error (n, msg);
      exit_code n
    in
    try
      let jobs, args =
        Jobs.parse ~code:700
          ~default:(max 1 (min 8 (Domain.recommended_domain_count ())))
          args
      in
      let profile, args = Profile.extract args in
      let check = List.mem "--check" args in
      let ids = List.filter (( <> ) "--check") args in
      if
        duplicate
        || List.length args > List.length ids + 1
        || not (List.for_all Validate.valid_id ids)
      then Fs.fail 700 usage;
      let r = Status.run ?profile ~jobs ids in
      if json then emit r
      else (
        human r;
        List.iter error r.errors);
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
