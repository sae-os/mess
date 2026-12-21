open Mess_core
open Update

let () =
  let oid c = Option.get (Oid.parse (String.make 40 c)) in
  let a = oid 'a' and b = oid 'b' in
  let p =
    Project.
      {
        id = "kernel";
        path = "kernel";
        remote = "https://host/a";
        parent = None;
        revision = Branch "main";
      }
  in
  let t = { p with id = "libc"; path = "libc"; revision = Tag "v1" } in
  let ws =
    Project.
      {
        name = "OS";
        format = 1;
        profiles = { groups = []; default = "full" };
        projects = [ t; p ];
      }
  in
  let opts = { ids = []; accept = []; dry_run = false } in
  let lock, _ = plan opts ws None (fun _ -> a) in
  let partial = { opts with ids = [ "kernel" ] } in
  let _, changes =
    plan partial ws (Some lock) (fun x ->
        assert (x = p);
        b)
  in
  assert (List.map (fun c -> c.state) changes = [ Updated; Preserved ]);
  let refuse f =
    match f () with
    | exception Fs.Failure (630, _) -> ()
    | _ -> failwith "expected rejection"
  in
  List.iter
    (fun ids ->
      refuse (fun () ->
          plan { opts with ids } ws (Some lock) (fun _ -> assert false)))
    [ [ "x" ]; [ "kernel"; "kernel" ] ];
  refuse (fun () -> plan partial ws None (fun _ -> assert false));
  refuse (fun () ->
      plan partial { ws with projects = [ p ] } (Some lock) (fun _ ->
          assert false));
  refuse (fun () ->
      plan partial
        { ws with projects = [ p; { t with path = "other" } ] }
        (Some lock)
        (fun _ -> assert false));
  let approved = { opts with accept = [ ("libc", b) ] } in
  refuse (fun () -> plan approved ws (Some lock) (fun _ -> a));
  List.iter
    (fun o ->
      match plan o ws (Some lock) (fun _ -> b) with
      | exception Moved _ -> ()
      | _ -> failwith "moved tag")
    [ opts; { opts with accept = [ ("libc", a) ] } ];
  ignore (plan approved ws (Some lock) (fun _ -> b))
