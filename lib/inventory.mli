type observation = {
  head : Oid.t;
  branch : string option;
  dirty : bool;
  changes : string list;
  busy : bool;
}

type t = Missing | Present of observation

val inspect : string -> string -> State.entry option -> Project.project -> t
val verify_layout : string -> string -> unit
val observe : ?filters:string list -> string -> observation
val changes : string -> string list
