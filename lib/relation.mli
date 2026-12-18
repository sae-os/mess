type t =
  | Equal
  | Ahead of int
  | Behind of int
  | Diverged of int * int
  | Unknown

val compare : string -> Oid.t -> Oid.t option -> t
