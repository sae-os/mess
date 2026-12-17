type t = string

let parse s =
  if
    String.length s = 40
    && String.for_all
         (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false)
         s
  then Some s
  else None

let to_string t = t
