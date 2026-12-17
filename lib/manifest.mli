val decode : Sexp.t -> (Project.document, Diagnostic.t) result
val parse : string -> (Project.workspace, Diagnostic.t list) result

val located :
  string -> (Project.workspace * Project.document, Diagnostic.t list) result
