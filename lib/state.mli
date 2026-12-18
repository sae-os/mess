type entry = {
  id : string;
  path : string;
  remote : string;
  checkout : string;
  installed : Oid.t;
}

val encode : string -> entry list -> string
val decode : string -> string -> entry list
val load : string -> string -> Fs.snapshot * entry list

val save :
  string -> string -> Fs.snapshot -> entry list -> Fs.snapshot * entry list

val marker : string -> entry -> string
val check_marker : string -> string -> entry -> unit
