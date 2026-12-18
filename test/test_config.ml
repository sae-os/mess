open Mess_core

let () =
  let id = Config.create () in
  assert (id <> Config.create ());
  let text = Config.encode id in
  assert (Config.decode text = id);
  let invalid code f =
    match f () with
    | exception Fs.Failure (n, _) -> assert (n = code)
    | _ -> failwith "accepted invalid config"
  in
  invalid 450 (fun () -> Config.decode "(config (unknown))");
  invalid 451 (fun () ->
      Config.decode
        (let i = String.index text '1' in
         String.sub text 0 i ^ "2"
         ^ String.sub text (i + 1) (String.length text - i - 1)));
  Fs.temporary "." (fun root ->
      let root = root ^ "/workspace" in
      Unix.mkdir root 0o700;
      Unix.mkdir (root ^ "/.mess") 0o700;
      Fs.write (root ^ "/.mess/config.sexp") text;
      let child = root ^ "/child" in
      Unix.mkdir child 0o700;
      Unix.mkdir (child ^ "/.git") 0o700;
      assert (Workspace.discover child = Some (Unix.realpath root));
      Unix.symlink "../.mess" (child ^ "/.mess");
      invalid 450 (fun () -> Workspace.discover child))

let () =
  let config = Config.bind (Config.create ()) (String.make 64 'b') in
  assert (Config.decode (Config.encode config) = config);
  match Workspace.init ~overrides:"bad" None with
  | exception Fs.Failure (400, _) -> ()
  | _ -> failwith "overrides without commit"
