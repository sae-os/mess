open Project

let lower = function 'a' .. 'z' -> true | _ -> false
let digit = function '0' .. '9' -> true | _ -> false

let portable c =
  lower (Char.lowercase_ascii c) || digit c || String.contains "._-" c

let valid_id s =
  s <> ""
  && lower s.[0]
  && String.for_all (fun c -> portable c && Char.lowercase_ascii c = c) s

let components = String.split_on_char '/'

let valid_path s =
  List.for_all
    (fun part ->
      (not
         (List.mem
            (String.lowercase_ascii part)
            [ ""; "."; ".."; ".git"; ".mess" ]))
      && String.for_all portable part)
    (components s)

let clean s = String.for_all (fun c -> c > ' ' && c <> '\127') s

let split delimiter s =
  match String.index_opt s delimiter with
  | None -> None
  | Some i ->
      Some (String.sub s 0 i, String.sub s (i + 1) (String.length s - i - 1))

let valid_host host =
  let name, port =
    match split ':' host with
    | None -> (host, true)
    | Some (name, p) ->
        ( name,
          String.for_all digit p
          &&
          match int_of_string_opt p with
          | Some n -> n > 0 && n <= 65535
          | None -> false )
  in
  port
  && List.for_all
       (fun label ->
         label <> ""
         && label.[0] <> '-'
         && label.[String.length label - 1] <> '-'
         && String.for_all (fun c -> portable c && c <> '_') label)
       (String.split_on_char '.' name)

let valid_remote url =
  let ssh = String.starts_with ~prefix:"ssh://" url in
  let len = if ssh then 6 else 8 in
  (ssh || String.starts_with ~prefix:"https://" url)
  && clean url
  && (not (String.exists (String.contains "?#\\") url))
  &&
  match split '/' (String.sub url len (String.length url - len)) with
  | None -> false
  | Some (authority, path) ->
      let user, host =
        match split '@' authority with
        | None -> (true, authority)
        | Some (u, h) -> (ssh && u <> "" && String.for_all portable u, h)
      in
      user && valid_host host
      && List.exists (fun s -> s <> "") (components path)

let valid_ref s =
  let rec pairs i =
    i >= String.length s
    || (not
          ((s.[i - 1] = '.' && s.[i] = '.') || (s.[i - 1] = '@' && s.[i] = '{')))
       && pairs (i + 1)
  in
  s <> ""
  && s.[0] <> '-'
  && s.[String.length s - 1] <> '.'
  && clean s
  && (not (String.exists (String.contains "~^:?*[\\") s))
  && pairs 1
  && List.for_all
       (fun c ->
         c <> "" && c.[0] <> '.' && not (String.ends_with ~suffix:".lock" c))
       (components s)

let valid_revision = function
  | Branch s -> s <> "HEAD" && valid_ref s
  | Tag s -> valid_ref s
  | Commit s ->
      String.length s = 40
      && String.for_all
           (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false)
           s

let workspace (doc : document) =
  let errors = ref [] in
  let report ?secondary ?hint code span msg =
    errors := Diagnostic.make ?secondary ?hint code span msg :: !errors
  in
  let ids = Hashtbl.create 16 and paths = Hashtbl.create 16 in
  let unique table key span code label =
    match Hashtbl.find_opt table key with
    | Some first ->
        report
          ~secondary:(first, "first declared here")
          ~hint:("choose a unique " ^ label)
          code span
          ("duplicate " ^ label ^ " '" ^ key ^ "'")
    | None -> Hashtbl.add table key span
  in
  if
    String.trim doc.name = ""
    || String.exists (fun c -> c < ' ' || c = '\127') doc.name
  then report 200 doc.name_span "expected a printable workspace name";
  List.iter
    (fun d ->
      let p = d.project in
      if not (valid_id p.id) then
        report 202 d.id_span "invalid project identifier"
      else unique ids p.id d.id_span 201 "project identifier";
      if not (valid_path p.path) then
        report 203 d.path_span "invalid or reserved project path"
      else
        unique paths
          (String.lowercase_ascii p.path)
          d.path_span 204 "project path";
      if not (valid_remote p.remote) then
        report 205 d.remote_span "expected an HTTPS or SSH repository URL";
      if not (valid_revision p.revision) then
        report 206 d.revision_span "invalid revision selector")
    doc.declarations;
  (* Lexicographic component order puts each parent before all its children. *)
  let sorted =
    List.map
      (fun d -> (components (String.lowercase_ascii d.project.path), d))
      doc.declarations
    |> List.sort (fun (a, _) (b, _) -> List.compare String.compare a b)
  in
  let rec prefix a b =
    match (a, b) with
    | [], _ :: _ -> true
    | x :: xs, y :: ys when x = y -> prefix xs ys
    | _ -> false
  in
  let rec walk stack = function
    | [] -> ()
    | (parts, d) :: rest as pending -> (
        match stack with
        | (prev, _) :: tail when not (prefix prev parts) -> walk tail pending
        | _ ->
            let p = d.project in
            let ancestor =
              match stack with
              | [] -> None
              | (_, parent) :: _ -> Some parent.project
            in
            let where = Option.value ~default:d.path_span d.parent_span in
            (match (p.parent, ancestor) with
            | None, None -> ()
            | Some id, _ when id = p.id ->
                report 207 where "a project cannot parent itself"
            | Some id, _ when not (Hashtbl.mem ids id) ->
                report 208 where "unknown parent"
            | Some id, Some a
              when a.id = id && String.starts_with ~prefix:(a.path ^ "/") p.path
              ->
                ()
            | _, Some a ->
                report 209 where
                  ("expected nearest parent " ^ a.id ^ " and matching path case")
            | _, None -> report 210 where "parent is not a path ancestor");
            walk ((parts, d) :: stack) rest)
  in
  walk [] sorted;
  match !errors with
  | [] ->
      Ok
        {
          format = 1;
          name = doc.name;
          projects = List.map (fun d -> d.project) doc.declarations;
        }
  | errors ->
      Error
        (List.stable_sort
           (fun (a : Diagnostic.t) b ->
             Int.compare a.primary.start.offset b.primary.start.offset)
           (List.rev errors))
