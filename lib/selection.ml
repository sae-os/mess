let choose (project : _ -> Project.project) ids pins =
  let by_id = Hashtbl.create 16
  and selected = Hashtbl.create 16
  and explicit = Hashtbl.create 16 in
  List.iter (fun p -> Hashtbl.add by_id (project p).id p) pins;
  List.iter
    (fun id ->
      if Hashtbl.mem explicit id then Fs.fail 700 ("duplicate project " ^ id);
      Hashtbl.add explicit id ())
    ids;
  let order = ref [] in
  let rec add id =
    if not (Hashtbl.mem selected id) then (
      let pin =
        match Hashtbl.find_opt by_id id with
        | Some p -> p
        | None -> Fs.fail 700 ("unknown project " ^ id)
      in
      Option.iter add (project pin).parent;
      Hashtbl.add selected id ();
      order := (pin, ids <> [] && not (Hashtbl.mem explicit id)) :: !order)
  in
  List.iter
    (fun p ->
      if ids = [] || Hashtbl.mem explicit (project p).id then add (project p).id)
    pins;
  List.iter add ids;
  List.rev !order

let select ids pins = choose (fun (p : Lockfile.pin) -> p.project) ids pins
let projects ids ps = choose Fun.id ids ps

let resolve (profiles : Project.profiles) profile ids =
  match (profile, ids) with
  | Some _, _ :: _ -> Fs.fail 700 "cannot combine --profile and project IDs"
  | None, _ :: _ -> ids
  | _, [] -> (
      let name = Option.value profile ~default:profiles.default in
      if name = "full" then []
      else
        match List.assoc_opt name profiles.groups with
        | Some members -> members
        | None -> Fs.fail 700 ("unknown profile " ^ name))
