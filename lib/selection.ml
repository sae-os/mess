let select ids pins =
  let by_id = Hashtbl.create 16
  and selected = Hashtbl.create 16
  and explicit = Hashtbl.create 16 in
  List.iter (fun (p : Lockfile.pin) -> Hashtbl.add by_id p.project.id p) pins;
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
      Option.iter add pin.project.parent;
      Hashtbl.add selected id ();
      order := (pin, ids <> [] && not (Hashtbl.mem explicit id)) :: !order)
  in
  List.iter
    (fun (p : Lockfile.pin) ->
      if ids = [] || Hashtbl.mem explicit p.project.id then add p.project.id)
    pins;
  List.iter add ids;
  List.rev !order
