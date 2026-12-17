type kind = Open | Close | Atom of string | Quoted of string
type token = { kind : kind; span : Span.t }

let max_bytes = 4 * 1024 * 1024

exception Invalid of Diagnostic.t

let scan_with_limits ~bytes ~tokens source =
  let n = String.length source and pos = ref Span.origin in
  let i () = !pos.offset in
  let fail code start msg =
    raise (Invalid (Diagnostic.make code (Span.between start !pos) msg))
  in
  let peek () = source.[i ()] in
  let next () =
    let d = String.get_utf_8_uchar source (i ()) in
    if not (Uchar.utf_decode_is_valid d) then fail 1 !pos "invalid UTF-8";
    let u = Uchar.utf_decode_uchar d in
    if Uchar.to_int u = 0 then fail 2 !pos "embedded NUL";
    pos := Span.advance !pos (Uchar.utf_decode_length d) u
  in
  let quoted start =
    let b = Buffer.create 32 in
    next ();
    while i () < n && peek () <> '"' do
      (if peek () = '\\' then (
         let slash = !pos in
         next ();
         if i () = n || (peek () <> '"' && peek () <> '\\') then
           fail 3 slash "invalid escape";
         Buffer.add_char b (peek ());
         next ())
       else
         let j = i () in
         next ();
         Buffer.add_substring b source j (i () - j));
      if Buffer.length b > 65536 then fail 4 start "string exceeds 64 KiB"
    done;
    if i () = n then fail 5 start "unterminated string";
    next ();
    Quoted (Buffer.contents b)
  in
  let space = function ' ' | '\t' | '\n' | '\r' -> true | _ -> false in
  let delimiter = function '(' | ')' | ';' | '"' -> true | c -> space c in
  let rec loop count acc =
    if i () = n then Ok (List.rev acc, !pos)
    else
      match peek () with
      | c when space c ->
          next ();
          loop count acc
      | ';' ->
          while i () < n && peek () <> '\n' do
            next ()
          done;
          loop count acc
      | c ->
          let start = !pos in
          if count >= tokens then fail 6 start "token limit exceeded";
          let kind =
            match c with
            | '(' ->
                next ();
                Open
            | ')' ->
                next ();
                Close
            | '"' -> quoted start
            | _ ->
                while i () < n && not (delimiter (peek ())) do
                  next ()
                done;
                Atom (String.sub source start.offset (i () - start.offset))
          in
          loop (count + 1) ({ kind; span = Span.between start !pos } :: acc)
  in
  try
    if n > bytes then fail 7 !pos "input exceeds size limit";
    loop 0 []
  with Invalid d -> Error d

let scan = scan_with_limits ~bytes:max_bytes ~tokens:250000
