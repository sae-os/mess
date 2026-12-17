type t

val create : unit -> t
val encode : t -> string
val decode : string -> t
val manifest : string
val uuid : t -> string
val valid : string -> bool
