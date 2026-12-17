val parse : string -> (Sexp.t, Diagnostic.t) result

val parse_with_limits :
  bytes:int -> tokens:int -> string -> (Sexp.t, Diagnostic.t) result
