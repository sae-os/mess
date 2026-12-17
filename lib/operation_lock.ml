let with_writer root f =
  let path = Filename.concat root ".mess/operation.lock" in
  Fs.with_regular ~lock:true path (fun fd ->
      (try Unix.lockf fd Unix.F_TLOCK 0
       with Unix.Unix_error ((Unix.EAGAIN | Unix.EACCES), _, _) ->
         Fs.fail 641 "workspace busy");
      f ())
