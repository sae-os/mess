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
