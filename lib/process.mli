type output = { status : Unix.process_status; stdout : string; stderr : string }

val run : ?limit:int -> ?env:string array -> string -> string list -> output
val retry : (unit -> 'a) -> 'a
