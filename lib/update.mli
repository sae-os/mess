type state = New | Updated | Unchanged | Removed | Preserved | Blocked

type change = {
  id : string;
  state : state;
  previous : Oid.t option;
  resolved : Oid.t option;
}

type report = {
  name : string;
  changes : change list;
  changed : bool;
  written : bool;
}

type options = {
  ids : string list;
  accept : (string * Oid.t) list;
  dry_run : bool;
}

type problem = { file : string; source : string; diagnostic : Diagnostic.t }

exception Invalid of problem list
exception Moved of string * change list

val verify : string -> Project.workspace

val plan :
  options ->
  Project.workspace ->
  Lockfile.t option ->
  (Project.project -> Oid.t) ->
  Lockfile.t * change list

val run : ?jobs:int -> options -> report

val locked :
  string -> Fs.snapshot * Fs.snapshot * Project.workspace * Lockfile.t

val ordered_pins :
  Project.workspace -> Lockfile.t -> (Project.project * Oid.t) list

val listing : string -> Project.workspace * (Project.project * Oid.t) list
