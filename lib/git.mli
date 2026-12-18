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

val local : string -> string list -> string
val config_values : string -> string -> string list
val has_commit : string -> Oid.t -> bool
val working : ?filters:string list -> string -> string list -> string
val clone_full : source -> string -> unit
val detach : string -> Oid.t -> unit
val ensure_commit : offline:bool -> string -> source -> Oid.t -> unit
val tree : string -> Oid.t -> string list
val ignored_paths : string -> string list -> string -> bool
