open Mess_core

let () =
  assert (
    Checkout.child_index
      [ "src"; "src/x"; "src/x"; "src/x/y"; "src/xxx"; "src/a/b"; "src2" ]
      "src"
    = [ "a/b"; "x"; "xxx" ]);
  Fs.temporary "." (fun root ->
      ignore (Git.local root [ "init"; "-q" ]);
      let check () =
        Checkout.check_tree ~root ~dir:root ~target:None
          ~children:[ "tools/child" ] ~simulate:true
      in
      Fs.write (root ^ "/.gitignore") "/tools/child/\n";
      ignore (Git.local root [ "add"; ".gitignore" ]);
      ignore
        (Git.local root
           [
             "-c";
             "user.name=t";
             "-c";
             "user.email=t@example.org";
             "-c";
             "commit.gpgSign=false";
             "commit";
             "-qm";
             "fixture";
           ]);
      check ();
      Unix.unlink (root ^ "/.gitignore");
      match check () with
      | exception Fs.Failure (742, _) -> ()
      | _ -> failwith "missing ignore")
