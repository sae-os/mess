type revision = Branch of string | Tag of string | Commit of string

type project = {
  id : string;
  path : string;
  remote : string;
  revision : revision;
  parent : string option;
}

type profiles = { groups : (string * string list) list; default : string }

type workspace = {
  profiles : profiles;
  format : int;
  name : string;
  projects : project list;
}

type declaration = {
  project : project;
  id_span : Span.t;
  path_span : Span.t;
  remote_span : Span.t;
  revision_span : Span.t;
  parent_span : Span.t option;
}

type document = {
  profiles : profiles;
  name : string;
  name_span : Span.t;
  declarations : declaration list;
}
