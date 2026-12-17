open Mess_core

let () =
  Fs.temporary "." (fun root ->
      Unix.mkdir (root ^ "/.mess") 0o700;
      let w = Config.uuid (Config.create ()) in
      let project =
        Project.
          {
            id = "p";
            path = "src";
            remote = "https://host/p";
            revision = Branch "main";
            parent = None;
          }
      in
      let oid = Option.get (Oid.parse (String.make 40 'a')) in
      let entry =
        State.
          {
            id = "p";
            path = "src";
            remote = project.remote;
            checkout = Config.uuid (Config.create ());
            installed = oid;
          }
      in
      let t = Pending.{ entry; previous = None } in
      Pending.start root w t;
      assert (Pending.load root w = Some t);
      assert (Pending.recover root w [] [ Lockfile.{ project; oid } ] t = Retry);
      (match Pending.recover root w [] [] t with
      | exception Fs.Failure (751, _) -> ()
      | _ -> failwith "changed pin");
      Pending.clear root w t;
      assert (Pending.load root w = None);
      Operation_lock.with_reader root ignore;
      assert (Fs.kind (root ^ "/.mess/operation.lock") = None))
