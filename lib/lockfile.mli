type object_format = Sha1
type pin = { project : Project.project; oid : Oid.t }
type t = { workspace : string; object_format : object_format; pins : pin list }
type located = { lock : t; doc : Project.document; oid_spans : Span.t list }

val max_bytes : int
val encode : t -> string
val decode : string -> (located, Diagnostic.t list) result

type issue = {
  diagnostic : Diagnostic.t;
  manifest_span : Span.t option;
  lock_span : Span.t option;
}

val check : Project.document -> located -> issue list
val quote : string -> string
