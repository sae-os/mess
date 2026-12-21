val select : string list -> Lockfile.pin list -> (Lockfile.pin * bool) list

val projects :
  string list -> Project.project list -> (Project.project * bool) list

val resolve : Project.profiles -> string option -> string list -> string list
