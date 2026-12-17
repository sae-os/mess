type t =
  | Null
  | Bool of bool
  | Int of int
  | String of string
  | Array of t list
  | Object of (string * t) list

let encode json =
  let b = Buffer.create 256 in
  let char = Buffer.add_char b and text = Buffer.add_string b in
  let quote s =
    char '"';
    let rec loop i =
      if i < String.length s then (
        let d = String.get_utf_8_uchar s i in
        let u = Uchar.utf_decode_uchar d in
        (match Uchar.to_int u with
        | 34 -> text "\\\""
        | 92 -> text "\\\\"
        | n when n < 32 -> Printf.bprintf b "\\u%04x" n
        | _ -> Buffer.add_utf_8_uchar b u);
        loop (i + Uchar.utf_decode_length d))
    in
    loop 0;
    char '"'
  in
  let sequence left right emit xs =
    char left;
    List.iteri
      (fun i item ->
        if i > 0 then char ',';
        emit item)
      xs;
    char right
  in
  let rec emit = function
    | Null -> text "null"
    | Bool v -> text (string_of_bool v)
    | Int i -> text (string_of_int i)
    | String s -> quote s
    | Array xs -> sequence '[' ']' emit xs
    | Object xs ->
        sequence '{' '}'
          (fun (k, v) ->
            quote k;
            char ':';
            emit v)
          xs
  in
  emit json;
  Buffer.contents b
