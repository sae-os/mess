type t = { entry : State.entry; previous : Oid.t option }
type recovery = Finish | Retry

val load : string -> string -> t option
val start : string -> string -> t -> unit
val clear : string -> string -> t -> unit

val recover :
  string -> string -> State.entry list -> Lockfile.pin list -> t -> recovery
