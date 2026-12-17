let rec wait pid =
  try Unix.waitpid [] pid with Unix.Unix_error (Unix.EINTR, _, _) -> wait pid

let perform f =
  try
    f ();
    Ok ()
  with
  | Fs.Failure (code, msg) -> Error (code, msg)
  | Sys.Break -> Error (760, "preparation cancelled")
  | Unix.Unix_error (e, op, path) ->
      Error (760, op ^ " " ^ path ^ ": " ^ Unix.error_message e)
  | Sys_error s -> Error (760, s)
  | _ -> Error (760, "preparation worker failed")

let run ~jobs tasks =
  if jobs < 1 || jobs > 64 then Fs.fail 700 "expected 1 to 64 jobs";
  let rec serial = function
    | [] -> Ok ()
    | (id, f) :: rest -> (
        match perform f with
        | Ok () -> serial rest
        | Error (code, msg) -> Error (id, code, msg))
  in
  if jobs = 1 then serial tasks
  else
    let children = Hashtbl.create jobs in
    let spawn (id, f) =
      let r, w = Unix.pipe ~cloexec:true () in
      match Unix.fork () with
      | 0 -> (
          Unix.close r;
          Sys.set_signal Sys.sigterm
            (Sys.Signal_handle (fun _ -> raise Sys.Break));
          Unix.putenv "GIT_TERMINAL_PROMPT" "0";
          Unix.putenv "GIT_ASKPASS" "/dev/null";
          Unix.putenv "SSH_ASKPASS" "/dev/null";
          (match
             (Sys.getenv_opt "GIT_SSH_COMMAND", Sys.getenv_opt "GIT_SSH")
           with
          | None, None -> Unix.putenv "GIT_SSH_COMMAND" "ssh -oBatchMode=yes"
          | _ -> ());
          match perform f with
          | Ok () -> Unix._exit 0
          | Error (code, msg) ->
              let text =
                Printf.sprintf "%d:%s" code
                  (String.sub msg 0 (min 2048 (String.length msg)))
              in
              (try ignore (Unix.write_substring w text 0 (String.length text))
               with _ -> ());
              Unix._exit 1)
      | pid ->
          Unix.close w;
          Hashtbl.add children pid (id, r)
      | exception ex ->
          Unix.close r;
          Unix.close w;
          raise ex
    in
    let cancel () =
      Hashtbl.iter
        (fun pid _ -> try Unix.kill pid Sys.sigterm with _ -> ())
        children;
      Hashtbl.iter
        (fun pid (_, fd) ->
          Unix.close fd;
          ignore (wait pid))
        children
    in
    let rec schedule tasks =
      match tasks with
      | task :: rest when Hashtbl.length children < jobs ->
          spawn task;
          schedule rest
      | _ when Hashtbl.length children = 0 -> Ok ()
      | _ ->
          let pid, status = wait (-1) in
          let id, fd = Hashtbl.find children pid in
          Hashtbl.remove children pid;
          let msg =
            let ic = Unix.in_channel_of_descr fd in
            Fun.protect
              ~finally:(fun () -> close_in_noerr ic)
              (fun () -> In_channel.input_all ic)
          in
          if status = Unix.WEXITED 0 then schedule tasks
          else
            let code, text =
              match String.index_opt msg ':' with
              | None -> (760, "worker exited unexpectedly")
              | Some i ->
                  ( int_of_string (String.sub msg 0 i),
                    String.sub msg (i + 1) (String.length msg - i - 1) )
            in
            Error (id, code, text)
    in
    Fun.protect ~finally:cancel (fun () -> schedule tasks)
