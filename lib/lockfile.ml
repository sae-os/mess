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

type issue = {
  diagnostic : Diagnostic.t;
  manifest_span : Span.t option;
  lock_span : Span.t option;
}

let check (manifest : document) located =
  let issues = ref [] in
  let stale ?manifest_span ?lock_span message =
    let primary =
      match (manifest_span, lock_span) with
      | Some s, _ -> s
      | _, Some s -> s
      | _ -> assert false
    in
    let diagnostic =
      Diagnostic.make ~hint:"run mess update in the workspace" 610 primary
        message
    in
    issues := { diagnostic; manifest_span; lock_span } :: !issues
  in
  if manifest.name <> located.lock.workspace then
    stale ~manifest_span:manifest.name_span ~lock_span:located.doc.name_span
      "workspace name differs";
  let pins = Hashtbl.create 16 in
  List.iter2
    (fun (decl : declaration) (pin, span) ->
      Hashtbl.add pins decl.project.id (decl, pin.oid, span))
    located.doc.declarations
    (List.combine located.lock.pins located.oid_spans);
  List.iter
    (fun (d : declaration) ->
      let p = d.project in
      match Hashtbl.find_opt pins p.id with
      | None -> stale ~manifest_span:d.id_span ("missing pin for " ^ p.id)
      | Some (old, oid, span) -> (
          Hashtbl.remove pins p.id;
          let diff key s t =
            stale ~manifest_span:s ~lock_span:t ("stale " ^ key ^ " for " ^ p.id)
          in
          let q = old.project in
          if p.path <> q.path then diff "path" d.path_span old.path_span;
          if p.remote <> q.remote then
            diff "remote" d.remote_span old.remote_span;
          if p.parent <> q.parent then
            diff "parent"
              (Option.value d.parent_span ~default:d.id_span)
              (Option.value old.parent_span ~default:old.id_span);
          if p.revision <> q.revision then
            diff "selector" d.revision_span old.revision_span
          else
            match p.revision with
            | Commit s when s <> Oid.to_string oid ->
                diff "commit" d.revision_span span
            | _ -> ()))
    manifest.declarations;
  List.iter
    (fun (d : declaration) ->
      if Hashtbl.mem pins d.project.id then
        stale ~lock_span:d.id_span ("extra pin " ^ d.project.id))
    located.doc.declarations;
  List.rev !issues
