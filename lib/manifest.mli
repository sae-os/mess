val decode : Sexp.t -> (Project.document, Diagnostic.t) result
val parse : string -> (Project.workspace, Diagnostic.t list) result
