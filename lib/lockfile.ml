open Sexp
open Project

type object_format = Sha1
type pin = { project : Project.project; oid : Oid.t }
type t = { workspace : string; object_format : object_format; pins : pin list }
type located = { lock : t; doc : Project.document; oid_spans : Span.t list }

let max_bytes = 16 * 1024 * 1024

let quote s =
  let b = Buffer.create 32 in
  Buffer.add_char b '"';
  String.iter
    (fun c ->
      if c = '"' || c = '\\' then Buffer.add_char b '\\';
      Buffer.add_char b c)
    s;
  Buffer.add_char b '"';
  Buffer.contents b

let encode lock =
  let b = Buffer.create 256 in
  let print fmt = Printf.bprintf b fmt in
  print "(lock\n  (format 1)\n  (workspace %s)\n  (object-format \"sha1\")"
    (quote lock.workspace);
  let field k v = print "\n    (%s %s)" k (quote v) in
  List.sort (fun a b -> String.compare a.project.id b.project.id) lock.pins
  |> List.iter (fun pin ->
      let p = pin.project in
      print "\n\n  (pin %s" (quote p.id);
      Option.iter (field "parent") p.parent;
      field "path" p.path;
      field "remote" p.remote;
      (match p.revision with
      | Branch r -> field "branch" r
      | Tag r -> field "tag" r
      | Commit r -> field "commit" r);
      field "oid" (Oid.to_string pin.oid);
      print ")");
  print ")\n";
  Buffer.contents b

exception Invalid of Diagnostic.t

let reject span msg = raise (Invalid (Diagnostic.make 601 span msg))

(* Retain the original spans while feeding shared fields to the manifest decoder. *)
let split_pin node =
  match node.value with
  | List (keyword :: id :: fields) when keyword.value = Atom "pin" ->
      let ids, fields =
        List.partition
          (fun f ->
            match f.value with
            | List ({ value = Atom "oid"; _ } :: _) -> true
            | _ -> false)
          fields
      in
      let oid =
        match ids with
        | [ { value = List [ _; { value = Quoted s; span } ]; _ } ] -> (
            match Oid.parse s with
            | None -> reject span "invalid SHA-1 object ID"
            | Some oid -> (oid, span))
        | _ -> reject node.span "expected exactly one quoted oid"
      in
      ( {
          node with
          value = List ({ keyword with value = Atom "project" } :: id :: fields);
        },
        oid )
  | _ -> reject node.span "expected a pin"

let decode source =
  let schema errors =
    Error (List.map (fun (d : Diagnostic.t) -> { d with code = 602 }) errors)
  in
  try
    match Parser.parse_with_limits ~bytes:max_bytes ~tokens:1000000 source with
    | Error d -> Error [ { d with code = 600 } ]
    | Ok tree -> (
        match tree.value with
        | List
            (key :: format
            :: ({ value = List [ name; value ]; _ } as workspace)
            :: obj :: pins)
          when key.value = Atom "lock" && name.value = Atom "workspace" -> (
            (match obj.value with
            | List
                [
                  { value = Atom "object-format"; _ };
                  { value = Quoted "sha1"; _ };
                ] ->
                ()
            | _ -> reject obj.span "expected object-format sha1");
            let projects, oids = List.split (List.map split_pin pins) in
            let tree =
              {
                tree with
                value =
                  List
                    ({ key with value = Atom "workspace" }
                    :: format
                    :: {
                         workspace with
                         value =
                           List [ { name with value = Atom "name" }; value ];
                       }
                    :: projects);
              }
            in
            match Manifest.decode tree with
            | Error d -> schema [ d ]
            | Ok doc -> (
                match Validate.workspace doc with
                | Error errors -> schema errors
                | Ok ws ->
                    let pins =
                      List.map2
                        (fun project (oid, _) -> { project; oid })
                        ws.projects oids
                    in
                    Ok
                      {
                        lock =
                          { workspace = ws.name; object_format = Sha1; pins };
                        doc;
                        oid_spans = List.map snd oids;
                      }))
        | _ ->
            reject tree.span
              "expected lock format, workspace, object-format and pins")
  with Invalid d -> Error [ d ]
