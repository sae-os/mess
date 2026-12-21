open Mess_core
open Sync

type mode = Normal | Quiet | Verbose

let extract args =
  let mode = ref Normal in
  let keep arg =
    let set value =
      if !mode <> Normal then
        Fs.fail 700 "choose either --verbose or --quiet once";
      mode := value;
      false
    in
    match arg with
    | "-v" | "--verbose" -> set Verbose
    | "-q" | "--quiet" -> set Quiet
    | _ -> true
  in
  let rest = List.filter keep args in
  (!mode, rest)

let run ~json mode f =
  if json || mode = Quiet then f ignore
  else
    let live =
      mode = Normal && Unix.isatty Unix.stderr
      && Sys.getenv_opt "TERM" <> Some "dumb"
      && Sys.getenv_opt "CI" = None
    in
    let start = Unix.gettimeofday () in
    let phase = ref "" and total = ref 0 and count = ref 0 in
    let active = Hashtbl.create 8 in
    (* A closed progress stream must not interrupt checkout publication. *)
    let emit fmt =
      Printf.ksprintf
        (fun text ->
          try
            prerr_string text;
            flush stderr
          with Sys_error _ -> ())
        fmt
    in
    let clear () = if live then emit "\r\027[K" in
    let display text =
      if live then (
        clear ();
        let text = String.sub text 0 (min 48 (String.length text)) in
        if !total = 0 then emit "%s" text
        else
          let filled = 12 * !count / !total in
          emit "[%s%s] %d/%d %s" (String.make filled '#')
            (String.make (12 - filled) '-')
            !count !total text)
      else if mode = Verbose then
        emit "[%7.3fs] %s\n" (Unix.gettimeofday () -. start) text
      else emit "%s\n" text
    in
    let progress = function
      | Reading -> display "Reading workspace and lockfile"
      | Selected (name, n, jobs) ->
          display (Printf.sprintf "%s: %d projects, jobs limit %d" name n jobs)
      | Phase (name, n) ->
          phase := name;
          total := n;
          count := 0;
          display
            (Printf.sprintf "%s %d project%s" name n
               (if n = 1 then "" else "s"))
      | Starting (action, id) ->
          if live then Hashtbl.replace active id action;
          display (action ^ " " ^ id)
      | Finished id ->
          incr count;
          if live then (
            Hashtbl.remove active id;
            match Seq.uncons (Hashtbl.to_seq active) with
            | Some ((current, action), _) -> display (action ^ " " ^ current)
            | None -> display (!phase ^ " " ^ id))
          else if mode = Verbose then
            display
              (Printf.sprintf "%s %s (%d/%d done)" !phase id !count !total)
    in
    Fun.protect ~finally:clear (fun () -> f progress)
