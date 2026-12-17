open Mess_core

let decode s = Result.bind (Parser.parse s) Manifest.decode

let () =
  let wrap s = "(workspace (format 1) (name \"OS\") " ^ s ^ ")" in
  let bad code s =
    match decode s with
    | Error d -> assert (d.code = code)
    | _ -> failwith "accepted invalid declaration"
  in
  bad 100 "(workspace)";
  bad 107 (wrap "");
  bad 102 (wrap "(name \"duplicate\")");
  bad 106 (wrap "(project \"x\")");
  bad 103 (wrap "(project \"x\" (path \"a\") (path \"b\"))");
  bad 105 (wrap "(project \"x\" (path a))");
  let doc =
    Result.get_ok
      (decode
         (wrap
            "(project \"x\" (tag \"v1\") (remote \"https://a/b\") (path \"p\"))"))
  in
  assert ((List.hd doc.declarations).project.revision = Tag "v1")
