val run :
  ?started:(string -> unit) ->
  ?finished:(string -> unit) ->
  jobs:int ->
  (string * (unit -> unit)) list ->
  (unit, string * int * string) result
(** Jobs perform independent preparation. Only the coordinator publishes. *)

val map : ?finished:('a -> unit) -> jobs:int -> ('a -> 'b) -> 'a list -> 'b list
(** Independent tasks with serializable results, returned in input order. *)
