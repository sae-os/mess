val run :
  jobs:int ->
  (string * (unit -> unit)) list ->
  (unit, string * int * string) result
(** Jobs perform independent preparation. Only the coordinator publishes. *)
