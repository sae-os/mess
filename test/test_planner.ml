open Mess_core
open Planner

let () =
  let oid c = Option.get (Oid.parse (String.make 40 c)) in
  let a = oid 'a' and b = oid 'b' in
  let project =
    Project.
      {
        id = "p";
        path = "src";
        remote = "https://host/p";
        parent = None;
        revision = Branch "main";
      }
  in
  let parent = Lockfile.{ project; oid = a } in
  let child =
    Lockfile.
      {
        project = { project with id = "c"; path = "src/x"; parent = Some "p" };
        oid = b;
      }
  in
  assert (
    Selection.select [ "c" ] [ child; parent ]
    = [ (parent, true); (child, false) ]);
  let record =
    Some
      State.
        {
          id = "p";
          path = "src";
          remote = project.remote;
          checkout = "x";
          installed = a;
        }
  in
  let s =
    Inventory.
      { head = a; branch = None; dirty = false; changes = []; busy = false }
  in
  let plan v = decide record b (Present v) in
  assert (plan s = Advance);
  assert (decide record a (Present s) = Keep);
  List.iter
    (fun obs ->
      match plan obs with Block _ -> () | _ -> failwith "unsafe movement")
    [
      { s with dirty = true };
      { s with branch = Some "dev" };
      { s with busy = true };
      { s with head = oid 'c' };
    ];
  match plan { s with head = b } with
  | Protect _ -> ()
  | _ -> failwith "lost drift"

let () =
  let row =
    Status.
      {
        id = "x";
        path = "x";
        implicit = false;
        head = None;
        installed = None;
        locked = None;
        branch = None;
        relation = Relation.Unknown;
        conditions = [ "missing" ];
      }
  in
  assert (not (Status.clean row));
  assert (
    not
      (Status.clean { row with relation = Equal; conditions = [ "modified" ] }))
