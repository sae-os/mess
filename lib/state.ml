type entry = {
  id : string;
  path : string;
  remote : string;
  checkout : string;
  installed : Oid.t;
}

let limit = 16 * 1024 * 1024

let marker workspace e =
  Printf.sprintf
    "(checkout\n\
    \  (format 1)\n\
    \  (workspace-id %S)\n\
    \  (checkout-id %S)\n\
    \  (project %S))\n"
    workspace e.checkout e.id

let check_marker root workspace e =
  let snap =
    Fs.snapshot ~limit:262144 (Filename.concat root ".git/mess.sexp")
  in
  if Fs.contents snap <> Some (marker workspace e) then
    Fs.fail 712 "missing or mismatched checkout marker"

let encode workspace entries =
  let b = Buffer.create 128 in
  let print fmt = Printf.bprintf b fmt in
  print "(state\n  (format 1)\n  (workspace-id %S)" workspace;
  List.sort (fun a b -> String.compare a.id b.id) entries
  |> List.iter (fun e ->
      print
        "\n\
        \  (checkout %S\n\
        \    (path %S)\n\
        \    (remote %s)\n\
        \    (checkout-id %S)\n\
        \    (last-installed %S))"
        e.id e.path (Lockfile.quote e.remote) e.checkout
        (Oid.to_string e.installed));
  print ")\n";
  Buffer.contents b

let decode workspace input =
  let open Sexp in
  let bad () = Fs.fail 750 "invalid state.sexp or wrong workspace identity" in
  let field key n =
    match n.value with
    | List [ { value = Atom k; _ }; { value = Quoted s; _ } ] when k = key -> s
    | _ -> bad ()
  in
  let seen = Hashtbl.create 16 in
  let unique key s =
    if Hashtbl.mem seen (key, s) then bad ();
    Hashtbl.add seen (key, s) ()
  in
  let read n =
    match n.value with
    | List
        [ { value = Atom "checkout"; _ }; { value = Quoted id; _ }; p; r; c; o ]
      ->
        let path = field "path" p
        and remote = field "remote" r
        and checkout = field "checkout-id" c in
        if
          not
            (Validate.valid_id id && Validate.valid_path path
            && Validate.valid_remote remote
            && Config.valid checkout)
        then bad ();
        unique 0 id;
        unique 1 (String.lowercase_ascii path);
        unique 2 checkout;
        let installed =
          match Oid.parse (field "last-installed" o) with
          | Some oid -> oid
          | None -> bad ()
        in
        { id; path; remote; checkout; installed }
    | _ -> bad ()
  in
  match Parser.parse_with_limits ~bytes:limit ~tokens:1000000 input with
  | Ok
      {
        value =
          List
            ({ value = Atom "state"; _ }
            :: {
                 value =
                   List
                     [ { value = Atom "format"; _ }; { value = Atom "1"; _ } ];
                 _;
               }
            :: w :: entries);
        _;
      }
    when field "workspace-id" w = workspace ->
      List.map read entries
  | _ -> bad ()

let load root workspace =
  let s = Fs.snapshot ~limit (Filename.concat root ".mess/state.sexp") in
  (s, match Fs.contents s with None -> [] | Some data -> decode workspace data)

let save root workspace s entries =
  let data = encode workspace entries in
  let verified = decode workspace data in
  if Fs.contents s <> Some data then
    Fs.replace ~private_file:true ~inputs:[] s data;
  let next = Fs.snapshot ~limit (Filename.concat root ".mess/state.sexp") in
  if Fs.contents next <> Some data then
    Fs.fail 631 "state changed after publication";
  (next, verified)
