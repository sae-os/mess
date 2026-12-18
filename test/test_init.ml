open Mess_core

let () =
  Fs.temporary "." (fun tmp ->
      let root = Unix.realpath tmp in
      Unix.putenv "HOME" root;
      let git args =
        assert (
          (Process.run "git" ([ "-C"; root ] @ args)).status = Unix.WEXITED 0)
      in
      git [ "init"; "-b"; "main" ];
      let dest = root ^ "/workspace" in
      let init () = Workspace.init ~destination:dest (Some root) in
      let commit () =
        git [ "add"; "manifest.sexp" ];
        git
          [
            "-c";
            "user.name=Tester";
            "-c";
            "user.email=t@example.org";
            "-c";
            "commit.gpgSign=false";
            "commit";
            "-m";
            "distribution";
          ]
      in
      Fs.write (root ^ "/manifest.sexp") "broken";
      commit ();
      (match init () with
      | exception Workspace.Invalid _ -> ()
      | _ -> failwith "broken manifest");
      assert (Fs.kind dest = None);
      Unix.unlink (root ^ "/manifest.sexp");
      Fs.write (root ^ "/manifest.sexp") (Fs.read "fixtures/valid/minimal.sexp");
      commit ();
      let report = init () in
      let id = report.revision in
      git [ "update-ref"; "refs/heads/" ^ id; "HEAD" ];
      git [ "update-ref"; "refs/tags/" ^ id; "HEAD" ];
      let exact =
        Workspace.init
          ~commit:(Option.get (Oid.parse id))
          ~destination:(root ^ "/exact") (Some root)
      in
      assert (exact.branch = None && exact.revision = id);
      assert (report.branch = Some "main" && report.workspace.name = "OS");
      assert (Workspace.discover dest = Some dest);
      assert (Fs.kind (dest ^ "/a") = None);
      match init () with
      | exception Fs.Failure (402, _) -> ()
      | _ -> failwith "destination exists")
