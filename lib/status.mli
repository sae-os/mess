type row = {
  id : string;
  path : string;
  implicit : bool;
  head : Oid.t option;
  installed : Oid.t option;
  locked : Oid.t option;
  branch : string option;
  relation : Relation.t;
  conditions : string list;
}

val clean : row -> bool

val inspect :
  jobs:int ->
  string ->
  string ->
  State.entry list ->
  Lockfile.pin list ->
  (Project.project * bool) list ->
  row list

type report = {
  workspace : string;
  lockfile : string;
  rows : row list;
  warnings : string list;
  errors : (int * string) list;
}

val synchronized : report -> bool
val run : ?profile:string -> ?jobs:int -> string list -> report
