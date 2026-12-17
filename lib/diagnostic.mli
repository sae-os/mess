type t = {
  code : int;
  message : string;
  primary : Span.t;
  secondary : (Span.t * string) option;
  hint : string option;
}

val make :
  ?secondary:Span.t * string -> ?hint:string -> int -> Span.t -> string -> t

val render : file:string -> source:string -> t -> string
