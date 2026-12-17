open Mess_core

let () =
  Resolver.with_session "." (fun resolve ->
      let get revision =
        resolve
          Project.
            {
              id = "a";
              path = "a";
              remote = "ssh://test@fixture.invalid/repo";
              parent = None;
              revision;
            }
        |> Oid.to_string
      in
      let first = Sys.getenv "FIRST" and second = Sys.getenv "SECOND" in
      assert (get (Branch "light") = second && get (Branch "main") = second);
      List.iter
        (fun tag -> assert (get (Project.Tag tag) = first))
        [ "light"; "annotated"; "nested" ];
      assert (get (Commit first) = first);
      List.iter
        (fun revision ->
          match get revision with
          | exception Fs.Failure _ -> ()
          | _ -> failwith "unexpected resolution")
        Project.
          [
            Branch "absent";
            Tag "tree";
            Tag "blob";
            Commit (Sys.getenv "TAG");
            Commit (String.make 40 'a');
          ])
