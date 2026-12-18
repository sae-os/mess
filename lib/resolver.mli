val with_session : string -> ((Project.project -> Oid.t) -> 'a) -> 'a

val parallel :
  jobs:int -> string -> Project.project list -> Project.project -> Oid.t
