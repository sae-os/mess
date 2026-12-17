type point = { offset : int; line : int; column : int }
type t = { start : point; stop : point }

val origin : point
val advance : point -> int -> Uchar.t -> point
val between : point -> point -> t
