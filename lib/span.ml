type point = { offset : int; line : int; column : int }
type t = { start : point; stop : point }

let origin = { offset = 0; line = 1; column = 1 }

let advance p bytes u =
  let offset = p.offset + bytes in
  if Uchar.to_int u = 10 then { offset; line = p.line + 1; column = 1 }
  else { p with offset; column = p.column + 1 }

let between start stop = { start; stop }
