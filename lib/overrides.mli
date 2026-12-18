val apply :
  string -> Project.workspace -> Lockfile.t -> Project.workspace * Lockfile.t

val fingerprint : string -> Lockfile.t -> string -> string

val effective :
  string ->
  Config.t ->
  Project.workspace ->
  Lockfile.t ->
  Project.workspace * Lockfile.t * Fs.snapshot
