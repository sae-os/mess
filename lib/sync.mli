type options = { ids : string list; dry_run : bool; offline : bool; jobs : int }

type row = {
  id : string;
  path : string;
  implicit : bool;
  mutable current : Oid.t option;
  target : Oid.t option;
  mutable action : Planner.action;
  mutable result : string;
  mutable conditions : string list;
}

type report = {
  requested : string list;
  workspace : string;
  rows : row list;
  mutable errors : (int * string) list;
  mutable applying : bool;
}

val run : ?profile:string -> options -> report
