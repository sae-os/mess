val discover : string -> string option
val manifest : string -> string

type report = {
  root : string;
  revision : string;
  branch : string option;
  workspace : Project.workspace;
  warnings : string list;
}

exception Invalid of string * Diagnostic.t list

val init :
  ?overrides:string ->
  ?commit:Oid.t ->
  ?reference:string ->
  ?destination:string ->
  string option ->
  report
