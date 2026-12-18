open Mess_core

let () =
  let r =
    Process.run "bash"
      [ "-c"; "head -c 100000 /dev/zero >&2; head -c 100000 /dev/zero; exit 8" ]
  in
  assert (
    r.status = Unix.WEXITED 8
    && String.length r.stdout = 100000
    && String.length r.stderr = 65536);
  assert ((Process.run "missing-mess-binary" []).status = Unix.WEXITED 127);
  Fs.temporary "." (fun p ->
      let dest = p ^ "/dest" in
      Fs.write dest "old";
      Fs.temporary p (fun src ->
          match Fs.publish src dest with
          | exception Fs.Failure (402, _) -> assert (Fs.read dest = "old")
          | _ -> failwith "replaced destination");
      Fs.guard (p ^ "/lock") (fun () ->
          match Fs.guard (p ^ "/lock") ignore with
          | exception Fs.Failure (403, _) -> ()
          | _ -> failwith "lock"))

let () =
  (match Process.run ~limit:16 "bash" [ "-c"; "printf %100000s x" ] with
  | exception Fs.Failure (620, _) -> ()
  | _ -> failwith "stdout limit");
  let child = Process.run "bash" [ "-c"; "kill -TERM $$" ] in
  assert (child.status = Unix.WSIGNALED Sys.sigterm);
  match Unix.waitpid [ Unix.WNOHANG ] (-1) with
  | exception Unix.Unix_error (Unix.ECHILD, _, _) -> ()
  | _ -> failwith "unreaped child"
