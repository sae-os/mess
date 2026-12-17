open Mess_core.Json

let () =
  assert (
    encode (Array [ Null; Bool true; Int 42; String "é\n\t\"\\" ])
    = {|[null,true,42,"é\u000a\u0009\"\\"]|});
  assert (String.is_valid_utf_8 (encode (String "\255")))
