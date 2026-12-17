exception Failure of int * string

val fail : int -> string -> 'a
val kind : string -> Unix.file_kind option
val publish : string -> string -> unit
val temporary : string -> (string -> 'a) -> 'a
val entropy : int -> string
val write : string -> string -> unit
val read : string -> string
val guard : string -> (unit -> 'a) -> 'a

type snapshot

val snapshot : limit:int -> string -> snapshot
val contents : snapshot -> string option
val verify : snapshot -> unit

val replace :
  ?private_file:bool -> inputs:snapshot list -> snapshot -> string -> unit

val with_regular : lock:bool -> string -> (Unix.file_descr -> 'a) -> 'a
val sync_dir : string -> unit
