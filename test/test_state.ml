open Mess_core

let () =
  let w = Config.uuid (Config.create ()) in
  let e =
    State.
      {
        id = "x";
        path = "a/b";
        remote = "https://host/r";
        checkout = Config.uuid (Config.create ());
        installed = Option.get (Oid.parse (String.make 40 'a'));
      }
  in
  let data = State.encode w [ e ] in
  assert (State.decode w data = [ e ]);
  List.iter
    (fun (id, s) ->
      match State.decode id s with
      | exception Fs.Failure (750, _) -> ()
      | _ -> failwith "invalid state accepted")
    [ ("wrong", data); (w, State.encode w [ e; e ]); (w, "()") ];
  Fs.temporary "." (fun root ->
      Unix.mkdir (root ^ "/.git") 0o700;
      Fs.write (root ^ "/.git/mess.sexp") (State.marker w e);
      State.check_marker root w e;
      match State.check_marker root w { e with id = "y" } with
      | exception Fs.Failure (712, _) -> ()
      | _ -> failwith "marker")

let () =
  Fs.temporary "." (fun root ->
      Unix.mkdir (Filename.concat root ".mess") 0o700;
      let id = Config.uuid (Config.create ()) in
      let before, _ = State.load root id in
      let after = State.save root id before [] in
      assert (after = State.load root id);
      match State.save root id before [] with
      | exception Fs.Failure (631, _) -> ()
      | _ -> failwith "stale state snapshot replaced")
