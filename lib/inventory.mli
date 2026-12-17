type observation = {
  head : Oid.t;
  branch : string option;
  dirty : bool;
  busy : bool;
}

type t = Missing | Present of observation

val inspect : string -> string -> State.entry option -> Project.project -> t
val verify_layout : string -> string -> unit
val observe : string -> observation
