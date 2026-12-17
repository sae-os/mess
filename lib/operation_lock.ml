let with_writer root f =
  let path = Filename.concat root ".mess/operation.lock" in
  Fs.with_regular ~lock:true path (fun fd ->
      (try Unix.lockf fd Unix.F_TLOCK 0
       with Unix.Unix_error ((Unix.EAGAIN | Unix.EACCES), _, _) ->
         Fs.fail 641 "workspace busy");
      f ())

let with_reader root f =
  let path = Filename.concat root ".mess/operation.lock" in
  let check fd =
    try Unix.lockf fd Unix.F_TRLOCK 0
    with Unix.Unix_error ((Unix.EAGAIN | Unix.EACCES), _, _) ->
      Fs.fail 641 "workspace busy"
  in
  match Fs.kind path with
  | Some _ ->
      Fs.with_regular ~lock:false path (fun fd ->
          check fd;
          f ())
  | None ->
      let result = f () in
      if Fs.kind path <> None then Fs.fail 641 "writer appeared during planning";
      result
