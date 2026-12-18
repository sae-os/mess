val select : string list -> Lockfile.pin list -> (Lockfile.pin * bool) list

val projects :
  string list -> Project.project list -> (Project.project * bool) list
