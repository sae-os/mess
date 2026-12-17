type object_format = Sha1
type pin = { project : Project.project; oid : Oid.t }
type t = { workspace : string; object_format : object_format; pins : pin list }
type located = { lock : t; doc : Project.document; oid_spans : Span.t list }

val max_bytes : int
val encode : t -> string
val decode : string -> (located, Diagnostic.t list) result
