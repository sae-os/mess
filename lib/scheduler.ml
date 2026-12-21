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

(* Project-level handlers may collect Sys.Break as an ordinary error.
   Coordinator cancellation must instead unwind the whole worker. *)
exception Cancelled

let configure_worker () =
  List.iter
    (fun signal ->
      Sys.set_signal signal (Sys.Signal_handle (fun _ -> raise Cancelled)))
    [ Sys.sigterm; Sys.sigint ];
  Unix.putenv "GIT_TERMINAL_PROMPT" "0";
  Unix.putenv "GIT_ASKPASS" "/dev/null";
  Unix.putenv "SSH_ASKPASS" "/dev/null";
  match (Sys.getenv_opt "GIT_SSH_COMMAND", Sys.getenv_opt "GIT_SSH") with
  | None, None -> Unix.putenv "GIT_SSH_COMMAND" "ssh -oBatchMode=yes"
  | _ -> ()

let run ?(started = ignore) ?(finished = ignore) ~jobs tasks =
  if jobs < 1 || jobs > 64 then Fs.fail 700 "expected 1 to 64 jobs";
  let rec serial = function
    | [] -> Ok ()
    | (id, f) :: rest -> (
        started id;
        match perform f with
        | Ok () ->
            finished id;
            serial rest
        | Error (code, msg) -> Error (id, code, msg))
  in
  if jobs = 1 then serial tasks
  else
    let children = Hashtbl.create jobs in
    let spawn (id, f) =
      started id;
      let r, w = Unix.pipe ~cloexec:true () in
      match Unix.fork () with
      | 0 -> (
          Unix.close r;
          configure_worker ();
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
          if status = Unix.WEXITED 0 then (
            finished id;
            schedule tasks)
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

(* Only private, close-on-exec pipes from our own forked workers carry
   marshalled values. No bytes from Git or workspace files are decoded here. *)
let map ?(finished = ignore) ~jobs f items =
  if jobs < 1 || jobs > 64 then Fs.fail 700 "expected 1 to 64 jobs";
  let input = Array.of_list items in
  let count = Array.length input in
  let workers = min jobs count in
  if jobs = 1 || count = 0 then
    List.map
      (fun item ->
        let result = f item in
        finished item;
        result)
      items
  else
    let max_bytes = 16 * 1024 * 1024 in
    let output = Array.make count None in
    let active = Hashtbl.create workers in
    let chunk = Bytes.create 65536 in
    let send fd value =
      let bytes = Marshal.to_bytes value [] in
      if Bytes.length bytes > max_bytes then
        Fs.fail 760 "worker result exceeds 16 MiB";
      let rec write pos =
        if pos < Bytes.length bytes then
          let n =
            Process.retry (fun () ->
                Unix.write fd bytes pos (Bytes.length bytes - pos))
          in
          if n = 0 then Unix._exit 1 else write (pos + n)
      in
      write 0
    in
    let spawn slot =
      let r, w = Unix.pipe ~cloexec:true () in
      match Unix.fork () with
      | 0 -> (
          try
            Unix.close r;
            Hashtbl.iter (fun fd _ -> Unix.close fd) active;
            configure_worker ();
            let index = ref slot in
            while !index < count do
              let result =
                try Ok (f input.(!index)) with
                | Fs.Failure (c, m) -> Error (c, m)
                | Unix.Unix_error (e, op, p) ->
                    Error (300, op ^ " " ^ p ^ ": " ^ Unix.error_message e)
                | Sys_error m -> Error (300, m)
              in
              send w result;
              index := !index + workers
            done;
            Unix._exit 0
          with _ -> Unix._exit 1)
      | pid ->
          Unix.close w;
          Hashtbl.add active r (pid, ref slot, Buffer.create 256)
      | exception ex ->
          Unix.close r;
          Unix.close w;
          raise ex
    in
    let cancel () =
      Hashtbl.iter
        (fun fd (pid, _, _) ->
          Unix.close fd;
          try Unix.kill pid Sys.sigterm with _ -> ())
        active;
      Hashtbl.iter (fun _ (pid, _, _) -> ignore (wait pid)) active
    in
    let failed () = Fs.fail 760 "inspection worker exited unexpectedly" in
    let drain fd =
      let pid, index, buf = Hashtbl.find active fd in
      let n =
        Process.retry (fun () -> Unix.read fd chunk 0 (Bytes.length chunk))
      in
      if n = 0 then (
        let _, status = wait pid in
        Hashtbl.remove active fd;
        Unix.close fd;
        if status <> Unix.WEXITED 0 || !index < count || Buffer.length buf <> 0
        then failed ())
      else (
        Buffer.add_subbytes buf chunk 0 n;
        let rec decode offset =
          let left = Buffer.length buf - offset in
          if left >= Marshal.header_size then (
            let header =
              Bytes.of_string (Buffer.sub buf offset Marshal.header_size)
            in
            let size = Marshal.total_size header 0 in
            if size > max_bytes then failed ();
            if size <= left then (
              if !index >= count then failed ();
              output.(!index) <-
                Some (Marshal.from_string (Buffer.sub buf offset size) 0);
              finished input.(!index);
              index := !index + workers;
              decode (offset + size))
            else offset)
          else offset
        in
        let consumed = decode 0 in
        if consumed > 0 then (
          let tail = Buffer.sub buf consumed (Buffer.length buf - consumed) in
          Buffer.clear buf;
          Buffer.add_string buf tail))
    in
    Fun.protect ~finally:cancel (fun () ->
        for i = 0 to workers - 1 do
          spawn i
        done;
        while Hashtbl.length active > 0 do
          let fds = List.of_seq (Hashtbl.to_seq_keys active) in
          let ready, _, _ =
            Process.retry (fun () -> Unix.select fds [] [] (-1.))
          in
          List.iter drain ready
        done;
        Array.to_list
          (Array.map
             (function
               | Some (Ok v) -> v
               | Some (Error (c, m)) -> Fs.fail c m
               | None -> failed ())
             output))
