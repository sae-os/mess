open Sexp
open Project

exception Decode of Diagnostic.t

let reject ?secondary code span message =
  raise (Decode (Diagnostic.make ?secondary code span message))

let decode_project node =
  match node.value with
  | List
      ({ value = Atom "project"; _ }
      :: { value = Quoted id; span = id_span }
      :: fields) ->
      let path = ref None
      and remote = ref None
      and parent = ref None
      and revision = ref None in
      let set key slot value span =
        match !slot with
        | None -> slot := Some (value, span)
        | Some (_, first) ->
            reject
              ~secondary:(first, "first declared here")
              103 span ("duplicate " ^ key)
      in
      List.iter
        (fun field ->
          match field.value with
          | List
              [
                { value = Atom key; span = key_span };
                { value = Quoted s; span };
              ] -> (
              match key with
              | "path" -> set key path s span
              | "remote" -> set key remote s span
              | "parent" -> set key parent s span
              | "branch" -> set "selector" revision (Branch s) span
              | "tag" -> set "selector" revision (Tag s) span
              | "commit" -> set "selector" revision (Commit s) span
              | _ -> reject 104 key_span "unknown project field")
          | _ -> reject 105 field.span "expected a field with one quoted value")
        fields;
      let required name = function
        | Some x -> x
        | None -> reject 106 id_span ("missing " ^ name)
      in
      let path, path_span = required "path" !path in
      let remote, remote_span = required "remote" !remote in
      let revision, revision_span = required "revision selector" !revision in
      let project =
        { id; path; remote; revision; parent = Option.map fst !parent }
      in
      {
        project;
        id_span;
        path_span;
        remote_span;
        revision_span;
        parent_span = Option.map snd !parent;
      }
  | _ -> reject 102 node.span "expected a project with a quoted identifier"

let decode tree =
  try
    match tree.value with
    | List
        ({ value = Atom "workspace"; _ }
        :: { value = List [ { value = Atom "format"; _ }; version ]; _ }
        :: {
             value =
               List
                 [
                   { value = Atom "name"; _ };
                   { value = Quoted name; span = name_span };
                 ];
             _;
           }
        :: projects) ->
        if version.value <> Atom "1" then
          reject 101 version.span "expected format 1";
        if projects = [] then
          reject 107 tree.span "workspace requires at least one project";
        Ok { name; name_span; declarations = List.map decode_project projects }
    | _ -> reject 100 tree.span "expected workspace with format and name"
  with Decode d -> Error d

let located source =
  match Result.bind (Parser.parse source) decode with
  | Error d -> Error [ d ]
  | Ok doc -> Result.map (fun ws -> (ws, doc)) (Validate.workspace doc)

let parse source = Result.map fst (located source)
