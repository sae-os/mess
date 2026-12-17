type kind = Open | Close | Atom of string | Quoted of string
type token = { kind : kind; span : Span.t }

val max_bytes : int
val scan : string -> (token list * Span.point, Diagnostic.t) result

val scan_with_limits :
  bytes:int ->
  tokens:int ->
  string ->
  (token list * Span.point, Diagnostic.t) result
