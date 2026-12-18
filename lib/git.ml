let ( / ) = Filename.concat

type source = { url : string; protocol : string }

let source url =
  if Validate.valid_remote url then
    {
      url;
      protocol =
        (if String.starts_with ~prefix:"ssh://" url then "ssh" else "https");
    }
  else if
    List.exists
      (fun prefix -> String.starts_with ~prefix url)
      [ "/"; "./"; "../" ]
  then { url = Unix.realpath url; protocol = "file" }
  else Fs.fail 500 "expected HTTPS, ssh:// or an explicit filesystem path"

let invoke ?limit ?(protocol = "") root args =
  let keep s =
    (not (String.starts_with ~prefix:"GIT_" s))
    || List.exists
         (fun prefix -> String.starts_with ~prefix s)
         [
           "GIT_ASKPASS=";
           "GIT_TERMINAL_PROMPT=";
           "GIT_SSH_COMMAND=";
           "GIT_SSH=";
         ]
  in
  let env = Array.to_list (Unix.environment ()) |> List.filter keep in
  let env =
    Array.of_list
      (("GIT_ALLOW_PROTOCOL=" ^ protocol)
      :: "GIT_NO_REPLACE_OBJECTS=1" :: "GIT_OPTIONAL_LOCKS=0"
      :: "GIT_NO_LAZY_FETCH=1" :: env)
  in
  Process.run ?limit ~env "git"
    ([
       "-C";
       root;
       "-c";
       "core.hooksPath=/dev/null";
       "-c";
       "core.fsmonitor=false";
       "-c";
       "submodule.recurse=false";
     ]
    @ args)

let checked op (r : Process.output) =
  match r.status with
  | Unix.WEXITED 0 -> r.stdout
  | Unix.WEXITED 127 -> Fs.fail 501 "Git unavailable on PATH"
  | _ -> Fs.fail 502 ("Git " ^ op ^ " failed")

let run root op args = checked op (invoke root (op :: args))
let available () = ignore (run "." "--version" [])

let line s =
  if String.ends_with ~suffix:"\n" s then String.sub s 0 (String.length s - 1)
  else s

let inspect root =
  let invalid () =
    Fs.fail 404 "run mess init at the root of an ordinary Git checkout"
  in
  if
    Fs.kind (root / ".git") <> Some Unix.S_DIR
    || Fs.kind (root / ".git/commondir") <> None
  then invalid ();
  let prefix =
    Unix.realpath root ^ "\n" ^ Unix.realpath (root / ".git") ^ "\n"
  in
  let result =
    run root "rev-parse"
      [
        "--show-toplevel";
        "--absolute-git-dir";
        "HEAD^{commit}";
        "--symbolic-full-name";
        "HEAD";
      ]
  in
  if not (String.starts_with ~prefix result) then invalid ();
  let offset = String.length prefix in
  match
    String.split_on_char '\n'
      (String.sub result offset (String.length result - offset))
  with
  | [ oid; name; "" ] when oid <> "" && name <> "" ->
      let branch =
        if name = "HEAD" then None
        else if String.starts_with ~prefix:"refs/heads/" name then
          Some (String.sub name 11 (String.length name - 11))
        else Some name
      in
      (oid, branch)
  | _ -> Fs.fail 502 "invalid repository identity"

let clone source ~reference dest =
  Option.iter
    (fun r ->
      if not (Validate.valid_ref r) then Fs.fail 500 "invalid revision name")
    reference;
  ignore
    (checked "clone"
       (invoke ~protocol:source.protocol "."
          [
            "clone";
            "--no-local";
            "--no-checkout";
            "--no-recurse-submodules";
            "--quiet";
            "--";
            source.url;
            dest;
          ]));
  let git op args = ignore (run dest op args) in
  let exists refname =
    let r = invoke dest [ "show-ref"; "--verify"; "--quiet"; refname ] in
    if r.status = Unix.WEXITED 1 then false
    else (
      ignore (checked "ref lookup" r);
      true)
  in
  let detached name =
    git "checkout" [ "--quiet"; "--detach"; name ^ "^{commit}"; "--" ]
  in
  match reference with
  | None -> git "read-tree" [ "--reset"; "-u"; "HEAD" ]
  | Some r -> (
      let remote = "refs/remotes/origin/" ^ r and tag = "refs/tags/" ^ r in
      match (exists remote && r <> "HEAD", exists tag) with
      | true, true -> Fs.fail 503 "ambiguous branch and tag"
      | true, false ->
          git "checkout" [ "--quiet"; "-B"; r; "--track"; remote; "--" ]
      | false, true -> detached tag
      | false, false when Validate.valid_revision (Project.Commit r) ->
          detached r
      | _ -> Fs.fail 503 "requested revision is unavailable")

let tracked root =
  let names op args =
    run root op args |> String.split_on_char '\000' |> List.filter (( <> ) "")
  in
  List.rev_append
    (names "ls-tree" [ "-rz"; "--name-only"; "HEAD" ])
    (names "ls-files" [ "-z"; "--cached" ])

let ignored root path =
  let r =
    invoke root [ "check-ignore"; "--no-index"; "-q"; "--"; path ^ "/" ]
  in
  if r.status = Unix.WEXITED 1 then false
  else (
    ignore (checked "ignore lookup" r);
    true)

(* Validated manifest paths use portable ASCII. Keep batches comfortably
   below argv limits. Fall back to individual queries on mixed invalid paths
   so one blocked checkout cannot mask other diagnostics. *)
let ignored_paths root paths =
  let found = Hashtbl.create 32 and fallback = Hashtbl.create 8 in
  let query batch =
    let args = List.map (fun p -> p ^ "/") batch in
    let r = invoke root ("check-ignore" :: "--no-index" :: "--" :: args) in
    match r.status with
    | Unix.WEXITED 0 ->
        String.split_on_char '\n' r.stdout
        |> List.iter (fun p -> Hashtbl.replace found p ())
    | Unix.WEXITED 1 -> ()
    | _ -> List.iter (fun p -> Hashtbl.replace fallback p ()) batch
  in
  let rec loop acc size = function
    | [] -> if acc <> [] then query acc
    | p :: rest as all ->
        let n = String.length p + 16 in
        if size + n > 65536 && acc <> [] then (
          query acc;
          loop [] 0 all)
        else loop (p :: acc) (size + n) rest
  in
  loop [] 0 paths;
  fun p ->
    if Hashtbl.mem fallback p then ignored root p
    else Hashtbl.mem found (p ^ "/")

let exclude_metadata root =
  let info = root / ".git/info" in
  (match Fs.kind info with
  | None -> Unix.mkdir info 0o700
  | Some Unix.S_DIR -> ()
  | _ -> Fs.fail 405 "unsafe .git/info");
  let path = info / "exclude" in
  let old =
    match Fs.kind path with
    | None -> ""
    | Some Unix.S_REG when (Unix.lstat path).st_nlink = 1 ->
        In_channel.with_open_bin path In_channel.input_all
    | _ -> Fs.fail 405 "unsafe Git exclude file"
  in
  if
    (not (ignored root ".mess"))
    && not (List.mem "/.mess/" (String.split_on_char '\n' old))
  then
    Out_channel.with_open_gen [ Open_creat; Open_append; Open_binary ]
      0o600 path (fun oc ->
        if old <> "" && not (String.ends_with ~suffix:"\n" old) then
          output_char oc '\n';
        output_string oc "/.mess/\n")

let init_bare dir =
  ignore (run dir "init" [ "--bare"; "--quiet"; "--object-format=sha1" ])

let remote_command dir src op args =
  checked op (invoke ~limit:1048576 ~protocol:src.protocol dir (op :: args))

let advertised dir src refname =
  remote_command dir src "ls-remote" [ "--refs"; "--"; src.url; refname ]

let fetch_commit dir src ~reference ~expected =
  ignore
    (remote_command dir src "fetch"
       [
         "--quiet";
         "--depth=1";
         "--no-tags";
         "--no-recurse-submodules";
         "--";
         src.url;
         reference;
       ]);
  let rev spec = line (run dir "rev-parse" [ "--verify"; spec ]) in
  if rev "FETCH_HEAD" <> Oid.to_string expected then
    Fs.fail 622 "reference changed during fetch; retry";
  let commit = rev "FETCH_HEAD^{commit}" in
  match Oid.parse commit with
  | Some oid -> oid
  | None -> Fs.fail 623 "unsupported object format"

let local root args = checked "inspection" (invoke root args)

let config_values dir pattern =
  let r = invoke dir [ "config"; "--null"; "--get-regexp"; pattern ] in
  if r.status = Unix.WEXITED 1 then []
  else
    String.split_on_char '\000' (checked "configuration lookup" r)
    |> List.filter (( <> ) "")

let has_commit dir oid =
  let r = invoke dir [ "cat-file"; "-t"; Oid.to_string oid ] in
  r.status = Unix.WEXITED 0 && line r.stdout = "commit"

(* No external filter processes during either inspection or checkout. *)
let working ?filters dir args =
  let overrides =
    (match filters with
      | Some xs -> xs
      | None ->
          config_values dir "^filter\\..*\\.(process|clean|smudge|required)$")
    |> List.concat_map (fun item ->
        let key = List.hd (String.split_on_char '\n' item) in
        [
          "-c";
          (key
          ^ if String.ends_with ~suffix:".required" key then "=false" else "=");
        ])
  in
  local dir (overrides @ args)

let clone_full src destination =
  ignore
    (remote_command "." src "clone"
       [
         "--quiet";
         "--no-local";
         "--no-checkout";
         "--no-recurse-submodules";
         "--reject-shallow";
         "--";
         src.url;
         destination;
       ])

let ensure_commit ~offline dir src oid =
  if not (has_commit dir oid) then (
    if offline then Fs.fail 730 ("unavailable offline: " ^ Oid.to_string oid);
    ignore
      (remote_command dir src "fetch"
         [
           "--quiet";
           "--no-tags";
           "--no-recurse-submodules";
           "--no-write-fetch-head";
           "--no-auto-maintenance";
           "--refmap=";
           "--";
           src.url;
           Oid.to_string oid;
         ]);
    if not (has_commit dir oid) then
      Fs.fail 731 "locked object is unavailable or not a commit")

let tree dir oid =
  let entries = local dir [ "ls-tree"; "-rz"; Oid.to_string oid ] in
  String.split_on_char '\000' entries
  |> List.filter_map (function
    | "" -> None
    | entry ->
        if String.starts_with ~prefix:"160000 " entry then
          Fs.fail 714 "gitlinks are unsupported";
        let i = String.index entry '\t' + 1 in
        Some (String.sub entry i (String.length entry - i)))

let detach dir oid =
  ignore
    (working dir
       [
         "checkout";
         "--quiet";
         "--detach";
         "--no-overwrite-ignore";
         Oid.to_string oid ^ "^{commit}";
         "--";
       ]);
  match inspect dir with
  | head, None when head = Oid.to_string oid -> ()
  | _ -> Fs.fail 732 "checkout did not reach the locked revision"
