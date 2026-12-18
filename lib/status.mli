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
  string ->
  string ->
  State.entry list ->
  Lockfile.pin list ->
  (Project.project * bool) list ->
  row list
