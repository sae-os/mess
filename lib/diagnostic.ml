type t = {
  code : int;
  message : string;
  primary : Span.t;
  secondary : (Span.t * string) option;
  hint : string option;
}

let make ?secondary ?hint code primary message =
  { code; message; primary; secondary; hint }

let render ~file ~source d =
  let b = Buffer.create 200 in
  let print fmt = Printf.bprintf b fmt in
  let p = d.primary.start in
  print "error[E%03d]: %s\n  --> %s:%d:%d\n" d.code d.message file p.line
    p.column;
  let excerpt marker (s : Span.t) label =
    let pos = s.start in
    let offset = min pos.offset (String.length source) in
    let rec rewind j remaining =
      if j = 0 || remaining = 0 || source.[j - 1] = '\n' then (j, remaining)
      else
        let c = Char.code source.[j - 1] in
        rewind (j - 1) (if c land 192 = 128 then remaining else remaining - 1)
    in
    let left, unused = rewind offset 80 in
    let rec finish j =
      if j = String.length source || j - offset >= 240 || source.[j] = '\n' then
        j
      else finish (j + 1)
    in
    let right = finish offset in
    let line = String.sub source left (right - left) in
    let line =
      if String.ends_with ~suffix:"\r" line then
        String.sub line 0 (String.length line - 1)
      else line
    in
    let line =
      String.map
        (fun c -> if Char.code c < 32 || Char.code c = 127 then ' ' else c)
        line
    in
    let line =
      if String.is_valid_utf_8 line then line
      else String.map (fun c -> if Char.code c > 127 then '?' else c) line
    in
    let width =
      if s.stop.line = pos.line then max 1 (s.stop.column - pos.column) else 1
    in
    print "%4d | %s\n     | %s%s%s\n" pos.line line
      (String.make (80 - unused) ' ')
      (String.make (min 80 width) marker)
      label
  in
  Option.iter (fun (s, label) -> excerpt '-' s (" " ^ label)) d.secondary;
  excerpt '^' d.primary "";
  Option.iter (print "help: %s\n") d.hint;
  Buffer.contents b
