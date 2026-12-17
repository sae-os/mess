val stage : string -> string -> State.entry -> unit
val verify : string -> string -> State.entry -> unit
val destination : string -> string -> string
val advance : string -> string -> State.entry -> unit
val children : string -> string list -> string list

val check_tree :
  root:string ->
  dir:string ->
  target:Oid.t option ->
  children:string list ->
  simulate:bool ->
  unit
