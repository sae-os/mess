val workspace :
  Project.document -> (Project.workspace, Diagnostic.t list) result

val valid_remote : string -> bool
val valid_ref : string -> bool
val valid_revision : Project.revision -> bool
val valid_id : string -> bool
val valid_path : string -> bool
