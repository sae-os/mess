open Mess_core

let () =
  let s = String.make 40 'a' in
  assert (Option.map Oid.to_string (Oid.parse s) = Some s);
  List.iter
    (fun s -> assert (Oid.parse s = None))
    [
      "";
      "abc";
      s ^ "0";
      String.uppercase_ascii s;
      String.make 64 '0';
      String.make 40 'g';
    ]
