open Mess_core
open Sync
open Json

let usage =
  "Usage: mess sync [--dry-run] [--offline] [--jobs N | -j N] [--json] [-v | \
   --verbose | -q | --quiet] [--profile NAME | PROJECT ...]"

let parse args =
  let jobs, args = Jobs.parse ~code:700 ~default:4 args in
  let rec loop opts = function
    | [] -> { opts with ids = List.rev opts.ids }
    | "--dry-run" :: rest when not opts.dry_run ->
        loop { opts with dry_run = true } rest
    | "--offline" :: rest when not opts.offline ->
        loop { opts with offline = true } rest
    | id :: rest when Validate.valid_id id ->
        loop { opts with ids = id :: opts.ids } rest
    | _ -> Fs.fail 700 usage
  in
  loop { ids = []; jobs; offline = false; dry_run = false } args

let action = function
  | Planner.Clone -> "clone"
  | Advance -> "advance"
  | Keep -> "keep"
  | Orphan -> "orphan"
  | Protect _ -> "protect"
  | Block _ -> "block"

let oid = function Some o -> String (Oid.to_string o) | None -> Null
let short = function Some o -> String.sub (Oid.to_string o) 0 7 | None -> "-"

let project r =
  Object
    [
      ("id", String r.id);
      ("path", String r.path);
      ("current", oid r.current);
      ("target", oid r.target);
      ("action", String (action r.action));
      ("result", String r.result);
      ("implicit", Bool r.implicit);
      ("conditions", Array (List.rev_map (fun s -> String s) r.conditions));
    ]

let status = function
  | 610 | 701 -> 1
  | 400 | 450 | 451 | 600 | 601 | 602 | 700 | 750 -> 2
  | 402 | 404 | 406 | 409 | 631 | 751 | 752 -> 3
  | 641 -> 5
  | n when (n >= 710 && n < 730) || (n >= 740 && n < 750) -> 3
  | _ -> 4

let run argv =
  let json = List.mem "--json" argv in
  let args = List.filter (( <> ) "--json") argv in
  let quiet = ref false in
  let opts =
    ref
      {
        ids = [];
        jobs = 4;
        dry_run = List.mem "--dry-run" args;
        offline = List.mem "--offline" args;
      }
  in
  let output ?(rows = []) ?(workspace = Null) ?(applying = false) errors =
    let rows = List.sort (fun a b -> String.compare a.id b.id) rows in
    let o = !opts in
    if json then
      print_endline
        (encode
           (Object
              [
                ("schema", Int 1);
                ("command", String "sync");
                ("workspace", workspace);
                ("success", Bool (errors = []));
                ("dry_run", Bool o.dry_run);
                ("offline", Bool o.offline);
                ("jobs", Int o.jobs);
                ("selection", String (if o.ids = [] then "all" else "partial"));
                ("projects", Array (List.map project rows));
                ( "errors",
                  Array
                    (List.map
                       (fun (code, message) ->
                         Object
                           [
                             ("code", String (Printf.sprintf "E%03d" code));
                             ("message", String message);
                           ])
                       errors) );
              ]))
    else (
      if not !quiet then (
        (match workspace with
        | String name ->
            Printf.printf "%s %s\n"
              (if o.dry_run then "Synchronization plan for" else "Synchronizing")
              name
        | _ -> ());
        if o.ids <> [] then
          Printf.printf "Selected projects: %d\nRequired ancestors: %d\n"
            (List.length o.ids)
            (List.length (List.filter (fun r -> r.implicit) rows));
        List.iter
          (fun r ->
            Printf.printf "  %s%s  %s -> %s  %s  %s\n" r.id
              (if r.implicit then " (ancestor)" else "")
              (short r.current) (short r.target) (action r.action) r.result;
            if r.result <> "blocked" && r.result <> "failed" then
              List.iter
                (fun msg ->
                  if msg = "requires download and target verification" then (
                    if o.dry_run then Printf.printf "    %s\n" msg)
                  else Printf.eprintf "warning[W700]: %s: %s\n" r.id msg)
                r.conditions)
          rows);
      List.iter
        (fun (code, msg) -> Printf.eprintf "error[E%03d]: %s\n" code msg)
        errors;
      if errors <> [] then
        prerr_endline
          (if applying then
             "Application interrupted. Inspect completed and pending \
              operations before retrying."
           else "No project working trees were changed.")
      else if o.dry_run then print_endline "Dry run. No changes written."
      else
        let count result =
          List.length (List.filter (fun r -> r.result = result) rows)
        in
        let cloned =
          List.length
            (List.filter
               (fun r -> r.action = Planner.Clone && r.result = "completed")
               rows)
        in
        if o.ids = [] && count "unchanged" = List.length rows then
          Printf.printf "All %d projects are already synchronized.\n"
            (List.length rows)
        else
          Printf.printf "%d cloned, %d updated, %d unchanged, %d preserved.\n"
            cloned
            (count "completed" - cloned)
            (count "unchanged") (count "preserved"));
    List.fold_left (fun acc (code, _) -> max acc (status code)) 0 errors
  in
  let fail c m = output [ (c, m) ] in
  try
    if args = [ "--help" ] && not json then (
      print_endline usage;
      0)
    else (
      if List.length argv - List.length args > 1 then
        Fs.fail 700 "duplicate --json";
      let profile, args = Profile.extract args in
      let mode, args = Progress.extract args in
      quiet := mode = Progress.Quiet;
      opts := parse args;
      let report =
        Progress.run ~json mode (fun progress ->
            Sync.run ~progress ?profile !opts)
      in
      opts := { !opts with ids = report.requested };
      output ~rows:report.rows ~workspace:(String report.workspace)
        ~applying:report.applying report.errors)
  with
  | Update.Invalid problems ->
      output
        (List.map
           (fun (p : Update.problem) ->
             let d = p.diagnostic in
             ( (if d.code = 610 then 701 else 700),
               Printf.sprintf "%s:%d:%d: %s" p.file d.primary.start.line
                 d.primary.start.column d.message ))
           problems)
  | Fs.Failure (610, _) ->
      fail 701 "manifest.lock is missing; run mess update to generate it"
  | Fs.Failure (c, m) -> fail c m
  | Unix.Unix_error (e, op, p) ->
      fail 300 (Printf.sprintf "%s %s: %s" op p (Unix.error_message e))
  | Sys_error s -> fail 300 s
  | Sys.Break -> fail 760 "sync cancelled"
  | End_of_file -> fail 300 "unexpected EOF"
