type t

val create : unit -> t
val encode : t -> string
val decode : string -> t
val manifest : string
