exception Failure of int * string

val fail : int -> string -> 'a
val kind : string -> Unix.file_kind option
val publish : string -> string -> unit
val temporary : string -> (string -> 'a) -> 'a
val entropy : int -> string
val write : string -> string -> unit
val read : string -> string
val guard : string -> (unit -> 'a) -> 'a
