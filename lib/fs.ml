exception Failure of int * string

let fail code msg = raise (Failure (code, msg))

let kind p =
  try Some (Unix.lstat p).st_kind
  with Unix.Unix_error (Unix.ENOENT, _, _) -> None

external rename_new : string -> string -> unit = "mess_publish"

let publish src dst =
  try rename_new src dst
  with Unix.Unix_error ((Unix.EEXIST | Unix.ENOTEMPTY), _, _) ->
    fail 402 ("destination already exists: " ^ dst)

let entropy n =
  In_channel.with_open_bin "/dev/urandom" (fun ic -> really_input_string ic n)

let write file data =
  Out_channel.with_open_gen [ Open_wronly; Open_creat; Open_excl; Open_binary ]
    0o600 file (fun oc -> output_string oc data)

let read file =
  let fd = Unix.openfile file [ O_RDONLY; O_NONBLOCK ] 0 in
  let ic = Unix.in_channel_of_descr fd in
  Fun.protect
    ~finally:(fun () -> close_in_noerr ic)
    (fun () ->
      let size = (Unix.fstat fd).st_size in
      really_input_string ic (min size (Lexer.max_bytes + 1)))

let rec cleanup path =
  match kind path with
  | None -> ()
  | Some Unix.S_DIR ->
      Array.iter
        (fun name -> cleanup (Filename.concat path name))
        (Sys.readdir path);
      Unix.rmdir path
  | _ -> Unix.unlink path

let temporary parent f =
  let path =
    Filename.concat parent
      (".mess-init-" ^ Digest.to_hex (Digest.string (entropy 16)))
  in
  Unix.mkdir path 0o700;
  let original = Unix.lstat path in
  Fun.protect
    ~finally:(fun () ->
      match Unix.lstat path with
      | s when s.st_ino = original.st_ino && s.st_dev = original.st_dev ->
          cleanup path
      | _ -> ()
      | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ())
    (fun () -> f path)

let guard path f =
  (try Unix.mkdir path 0o700
   with Unix.Unix_error (Unix.EEXIST, _, _) -> fail 403 "initialization busy");
  Fun.protect ~finally:(fun () -> Unix.rmdir path) f

external open_regular : string -> bool -> Unix.file_descr = "mess_open_regular"

let with_regular ~lock path f =
  (match kind path with
  | None | Some Unix.S_REG -> ()
  | _ -> fail 631 ("expected regular file: " ^ path));
  let fd = open_regular path lock in
  Fun.protect
    ~finally:(fun () -> Unix.close fd)
    (fun () ->
      let st = Unix.fstat fd in
      if st.st_kind <> Unix.S_REG || (lock && st.st_nlink <> 1) then
        fail 631 ("unsafe file: " ^ path);
      f fd)

type snapshot = {
  path : string;
  limit : int;
  data : (int * int * int * string) option;
}

let contents snap = Option.map (fun (_, _, _, s) -> s) snap.data

let snapshot ~limit path =
  let data =
    match kind path with
    | None -> None
    | Some _ ->
        with_regular ~lock:false path (fun fd ->
            let st = Unix.fstat fd in
            if st.st_size > limit then
              fail 600 ("file exceeds size limit: " ^ path);
            let b = Bytes.create st.st_size in
            let rec fill offset =
              if offset < st.st_size then (
                let n = Unix.read fd b offset (st.st_size - offset) in
                if n = 0 then fail 631 ("file changed during read: " ^ path);
                fill (offset + n))
            in
            fill 0;
            Some (st.st_dev, st.st_ino, st.st_perm land 0o777, Bytes.to_string b))
  in
  { path; limit; data }

let verify snap =
  if snapshot ~limit:snap.limit snap.path <> snap then
    fail 631 ("input changed during update: " ^ snap.path)

let sync_dir path =
  let fd = Unix.openfile path [ O_RDONLY; O_CLOEXEC ] 0 in
  Fun.protect ~finally:(fun () -> Unix.close fd) (fun () -> Unix.fsync fd)

let replace ?(private_file = false) ~inputs snap bytes =
  let parent = Filename.dirname snap.path in
  let tmp =
    Filename.concat parent (".mess-write-" ^ Digest.to_hex (entropy 16))
  in
  let fd = Unix.openfile tmp [ O_WRONLY; O_CREAT; O_EXCL; O_CLOEXEC ] 0o600 in
  let published = ref false in
  Fun.protect
    ~finally:(fun () -> if not !published then Unix.unlink tmp)
    (fun () ->
      Fun.protect
        ~finally:(fun () -> Unix.close fd)
        (fun () ->
          let rec write i =
            if i < String.length bytes then (
              let n =
                Unix.write_substring fd bytes i (String.length bytes - i)
              in
              if n = 0 then fail 640 "short lockfile write";
              write (i + n))
          in
          write 0;
          Unix.fchmod fd
            (if private_file then 0o600
             else
               match snap.data with
               | None -> 0o644
               | Some (_, _, perm, _) -> perm);
          Unix.fsync fd);
      List.iter verify inputs;
      verify snap;
      (match snap.data with
      | None -> publish tmp snap.path
      | Some _ -> Unix.rename tmp snap.path);
      published := true;
      try sync_dir parent
      with Unix.Unix_error _ ->
        fail 640 "lockfile replaced but directory synchronization failed")
