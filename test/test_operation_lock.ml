open Mess_core

let () =
  Fs.temporary "." (fun root ->
      Unix.mkdir (root ^ "/.mess") 0o700;
      Operation_lock.with_writer root (fun () ->
          match Unix.fork () with
          | 0 -> (
              try Operation_lock.with_writer root (fun () -> Unix._exit 1)
              with Fs.Failure (641, _) -> Unix._exit 0)
          | pid -> assert (snd (Unix.waitpid [] pid) = Unix.WEXITED 0));
      Operation_lock.with_writer root ignore;
      let file = root ^ "/manifest.lock" in
      let snap () = Fs.snapshot ~limit:100 file in
      let missing = snap () in
      Fs.replace ~inputs:[] missing "a";
      let refuse s =
        match Fs.replace ~inputs:[] s "bad" with
        | exception Fs.Failure (631, _) -> ()
        | _ -> failwith "unsafe replacement"
      in
      refuse missing;
      Unix.chmod file 0o640;
      let first = snap () in
      Fs.replace ~inputs:[] first "b";
      assert ((Unix.stat file).st_perm = 0o640);
      refuse first;
      assert (Fs.read file = "b");
      Unix.symlink file (file ^ ".link");
      match Fs.snapshot ~limit:100 (file ^ ".link") with
      | exception Fs.Failure (631, _) -> ()
      | _ -> failwith "followed link")
