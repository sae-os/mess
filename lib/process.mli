type output = { status : Unix.process_status; stdout : string; stderr : string }

val run : ?env:string array -> string -> string list -> output
