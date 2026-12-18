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

let () =
  let headers = "# branch.oid a\000# branch.head topic\000" in
  assert (Inventory.porcelain headers = ("a", "topic", []));
  let _, _, flags =
    Inventory.porcelain
      (headers ^ "2 RM path\000? old\npath\000u UU file\000? local\000")
  in
  assert (flags = [ "conflict"; "modified"; "staged"; "untracked" ]);
  match Inventory.porcelain (headers ^ "2 R. path\000") with
  | exception Fs.Failure (505, _) -> ()
  | _ -> failwith "missing rename source"
