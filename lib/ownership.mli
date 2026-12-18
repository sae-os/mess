type occupancy = Clear | Occupied | Blocked of string

val conflict : string list -> string -> string option
val inspect : string -> string -> occupancy

val check :
  string -> Project.document -> (string list, Diagnostic.t list) result

val index : string list -> string -> string option
val check_ancestors : string -> (string -> bool) -> string -> unit
