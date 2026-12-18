open Project
open Lockfile
open Sexp

let fingerprint uuid lock raw =
  let open Digest.BLAKE256 in
  to_hex
    (string
       ("mess-overrides-v1\000" ^ uuid ^ "\000" ^ encode lock ^ "\000" ^ raw))

let apply raw (ws : workspace) (lock : Lockfile.t) =
  let invalid () = Fs.fail 450 "invalid integration overrides" in
  let entries = Hashtbl.create 16 in
  let add = function
    | {
        value =
          List
            [
              { value = Atom "project"; _ };
              { value = Quoted id; _ };
              {
                value =
                  List
                    [
                      { value = Atom "remote"; _ }; { value = Quoted remote; _ };
                    ];
                _;
              };
              {
                value =
                  List
                    [
                      { value = Atom "commit"; _ }; { value = Quoted commit; _ };
                    ];
                _;
              };
            ];
        _;
      }
      when Validate.valid_id id
           && Validate.valid_remote remote
           && not (Hashtbl.mem entries id) -> (
        match Oid.parse commit with
        | None -> invalid ()
        | Some oid -> Hashtbl.add entries id (remote, oid))
    | _ -> invalid ()
  in
  (match
     Parser.parse_with_limits ~bytes:Lockfile.max_bytes ~tokens:1000000 raw
   with
  | Ok
      {
        value =
          List
            ({ value = Atom "overrides"; _ }
            :: {
                 value =
                   List
                     [ { value = Atom "format"; _ }; { value = Atom "1"; _ } ];
                 _;
               }
            :: rows);
        _;
      } ->
      List.iter add rows
  | _ -> invalid ());
  let resolve project =
    match Hashtbl.find_opt entries project.id with
    | None -> project
    | Some (remote, oid) ->
        { project with remote; revision = Commit (Oid.to_string oid) }
  in
  let projects = List.map resolve ws.projects in
  let pins =
    List.map
      (fun pin ->
        match Hashtbl.find_opt entries pin.project.id with
        | None -> pin
        | Some (_, oid) ->
            let project = resolve pin.project in
            Hashtbl.remove entries project.id;
            { project; oid })
      lock.pins
  in
  if Hashtbl.length entries <> 0 then Fs.fail 450 "unknown override project";
  ({ ws with projects }, { lock with pins })

let effective root cfg ws lock =
  let snap =
    Fs.snapshot ~limit:Lockfile.max_bytes
      (Filename.concat root ".mess/overrides.sexp")
  in
  match (Config.binding cfg, Fs.contents snap) with
  | None, None -> (ws, lock, snap)
  | Some hash, Some raw when hash = fingerprint (Config.uuid cfg) lock raw ->
      let ws, lock = apply raw ws lock in
      (ws, lock, snap)
  | _ -> Fs.fail 450 "missing or inconsistent integration metadata or baseline"
