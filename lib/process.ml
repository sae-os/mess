type output = { status : Unix.process_status; stdout : string; stderr : string }

let rec retry f = try f () with Unix.Unix_error (Unix.EINTR, _, _) -> retry f

let run ?(limit = max_int) ?(env = Unix.environment ()) prog args =
  let open Unix in
  let r, w = pipe ~cloexec:true () in
  let e, x = pipe ~cloexec:true () in
  match fork () with
  | 0 -> (
      try
        ignore (setsid ());
        dup2 w stdout;
        dup2 x stderr;
        List.iter
          (fun signal -> Sys.set_signal signal Sys.Signal_default)
          [ Sys.sigterm; Sys.sigint ];
        execvpe prog (Array.of_list (prog :: args)) env
      with _ -> _exit 127)
  | exception ex ->
      List.iter close [ r; w; e; x ];
      raise ex
  | pid ->
      close w;
      close x;
      let out = Buffer.create 256 and err = Buffer.create 256 in
      let active = ref [ r; e ]
      and buf = Bytes.create 16384
      and reaped = ref false in
      let wait () =
        let _, s = retry (fun () -> waitpid [] pid) in
        reaped := true;
        s
      in
      Fun.protect
        ~finally:(fun () ->
          List.iter (fun fd -> try close fd with _ -> ()) [ r; e ];
          if not !reaped then (
            (try kill (-pid) Sys.sigkill
             with _ -> ( try kill pid Sys.sigkill with _ -> ()));
            ignore (wait ())))
        (fun () ->
          while !active <> [] do
            let ready, _, _ = retry (fun () -> select !active [] [] (-1.)) in
            List.iter
              (fun fd ->
                let n = retry (fun () -> read fd buf 0 (Bytes.length buf)) in
                if n = 0 then active := List.filter (( <> ) fd) !active
                else if fd = r then (
                  if n > limit - Buffer.length out then
                    Fs.fail 620 "Git output limit exceeded";
                  Buffer.add_subbytes out buf 0 n)
                else
                  Buffer.add_subbytes err buf 0
                    (min n (65536 - Buffer.length err)))
              ready
          done;
          {
            status = wait ();
            stdout = Buffer.contents out;
            stderr = Buffer.contents err;
          })
