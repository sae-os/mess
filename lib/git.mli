type source

val source : string -> source
val available : unit -> unit
val clone : source -> reference:string option -> string -> unit
val inspect : string -> string * string option
val tracked : string -> string list
val ignored : string -> string -> bool
val exclude_metadata : string -> unit
val init_bare : string -> unit
val advertised : string -> source -> string -> string

val fetch_commit :
  string -> source -> reference:string -> expected:Oid.t -> Oid.t
