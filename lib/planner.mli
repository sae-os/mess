type action =
  | Clone
  | Advance
  | Keep
  | Protect of string
  | Block of int * string
  | Orphan

val decide : State.entry option -> Oid.t -> Inventory.t -> action
