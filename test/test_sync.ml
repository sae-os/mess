open Mess_core

let oid k = Option.get (Oid.parse (Sys.getenv k))

let () =
  Fs.temporary "." (fun tmp ->
      let root = Unix.realpath tmp ^ "/dist" in
      Unix.mkdir root 0o700;
      let input =
        {|(workspace (format 1) (name "OS")
 (project "k" (path "src/k") (remote "ssh://git@fixture.invalid/repo") (branch "main")))|}
      in
      Fs.write (root ^ "/manifest.sexp") input;
      Fs.write (root ^ "/.gitignore") "/src/\n";
      let git args = ignore (Git.local root args) in
      git [ "init"; "-q" ];
      git [ "add"; "." ];
      git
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
        ];
      let project = List.hd (Result.get_ok (Manifest.parse input)).projects in
      let pin key =
        let file = root ^ "/manifest.lock" in
        let data =
          Lockfile.encode
            {
              workspace = "OS";
              object_format = Sha1;
              pins = [ { project; oid = oid key } ];
            }
        in
        Fs.replace ~inputs:[] (Fs.snapshot ~limit:10000 file) data
      in
      let cwd = Sys.getcwd () in
      Fun.protect
        ~finally:(fun () -> Sys.chdir cwd)
        (fun () ->
          Sys.chdir root;
          ignore (Workspace.init None);
          assert ((Status.run []).lockfile = "missing");
          assert (Fs.kind ".mess/operation.lock" = None);
          let run dry_run offline =
            Sync.run { ids = []; dry_run; offline; jobs = 2 }
          in
          let success r =
            match r.Sync.errors with [] -> () | (_, msg) :: _ -> failwith msg
          in
          pin "FIRST";
          success (run true false);
          assert (Fs.kind ".mess/operation.lock" = None);
          assert ((run false true).errors <> []);
          success (run false false);
          assert (fst (Git.inspect "src/k") = Sys.getenv "FIRST");
          assert (Status.synchronized (Status.run []));
          let before = Unix.stat ".mess/state.sexp" in
          success (run false true);
          assert ((Unix.stat ".mess/state.sexp").st_ino = before.st_ino);
          pin "SECOND";
          let w = Config.uuid (Config.decode (Fs.read ".mess/config.sexp")) in
          let _, entries = State.load root w in
          let e = List.hd entries in
          let target = { e with installed = oid "SECOND" } in
          let pending =
            Pending.{ entry = target; previous = Some e.installed }
          in
          Pending.start root w pending;
          assert ((Status.run []).warnings <> []);
          assert (Pending.load root w = Some pending);
          Git.detach "src/k" target.installed;
          success (run false true);
          assert (Pending.load root w = None);
          assert (snd (State.load root w) = [ target ]);
          pin "FIRST";
          success (run false true);
          assert (fst (Git.inspect "src/k") = Sys.getenv "FIRST")))
