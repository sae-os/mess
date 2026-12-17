open Mess_core

let () =
  Fs.temporary "." (fun root ->
      let p =
        Project.
          {
            id = "x";
            path = "x";
            remote = "https://host/x";
            revision = Branch "main";
            parent = None;
          }
      in
      let check () = Inventory.inspect root "w" None p in
      assert (check () = Missing);
      Unix.mkdir (root ^ "/x") 0o700;
      match check () with
      | exception Fs.Failure (711, _) -> ()
      | _ -> failwith "adopted unmanaged path")
