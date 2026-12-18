type observation = {
  head : Oid.t;
  branch : string option;
  dirty : bool;
  changes : string list;
  busy : bool;
}

type t = Missing | Present of observation

let layout dir remote =
  if
    Fs.kind (dir ^ "/.git") <> Some Unix.S_DIR
    || Fs.kind (dir ^ "/.git/commondir") <> None
  then Fs.fail 712 "expected an ordinary checkout with a private .git directory";
  let config =
    Git.config_values dir
      {|^(remote\.origin\.url|extensions\.partialclone|remote\..*\.promisor|core\.sparsecheckout|filter\..*\.(process|clean|smudge|required))$|}
  in
  let filters, other =
    List.partition (String.starts_with ~prefix:"filter.") config
  in
  let origin, flags =
    List.partition (String.starts_with ~prefix:"remote.origin.url") other
  in
  if origin <> [ "remote.origin.url\n" ^ remote ] then
    Fs.fail 713 "origin URL differs from manifest";
  if
    flags |> List.exists (fun s -> not (String.ends_with ~suffix:"\nfalse" s))
    || List.exists
         (fun path -> Fs.kind (dir ^ "/.git/" ^ path) <> None)
         [ "shallow"; "objects/info/alternates"; "info/sparse-checkout" ]
  then Fs.fail 714 "unsupported sparse, shallow or partial checkout";
  filters

let verify_layout dir remote = ignore (layout dir remote)

let porcelain raw =
  let head = ref None and branch = ref None and flags = ref [] in
  let invalid () = Fs.fail 505 "invalid Git status output" in
  let add x = if not (List.mem x !flags) then flags := x :: !flags in
  let rec loop = function
    | [ "" ] -> (
        match (!head, !branch) with
        | Some oid, Some name -> (oid, name, List.sort String.compare !flags)
        | _ -> invalid ())
    | line :: rest when String.starts_with ~prefix:"# " line ->
        let field prefix v =
          if String.starts_with ~prefix line then (
            if !v <> None then invalid ();
            let n = String.length prefix in
            v := Some (String.sub line n (String.length line - n)))
        in
        field "# branch.oid " head;
        field "# branch.head " branch;
        loop rest
    | line :: rest when String.length line >= 3 && line.[1] = ' ' -> (
        match line.[0] with
        | '?' ->
            add "untracked";
            loop rest
        | 'u' ->
            add "conflict";
            loop rest
        | ('1' | '2') when String.length line > 5 && line.[4] = ' ' ->
            if line.[2] <> '.' then add "staged";
            if line.[3] <> '.' then add "modified";
            if line.[0] = '2' then
              match rest with
              | old :: tail when old <> "" -> loop tail
              | _ -> invalid ()
            else loop rest
        | _ -> invalid ())
    | _ -> invalid ()
  in
  loop (String.split_on_char '\000' raw)

let observe ?filters dir =
  let oid, branch =
    try Git.inspect dir
    with Fs.Failure (502, _) -> Fs.fail 715 "unborn or unreadable HEAD"
  in
  let head =
    match Oid.parse oid with Some v -> v | None -> Fs.fail 715 "invalid HEAD"
  in
  let busy =
    List.exists
      (fun p -> Fs.kind (dir ^ "/.git/" ^ p) <> None)
      [
        "index.lock";
        "rebase-merge";
        "rebase-apply";
        "MERGE_HEAD";
        "CHERRY_PICK_HEAD";
        "REVERT_HEAD";
        "BISECT_START";
        "sequencer";
        "REBASE_HEAD";
        "AUTO_MERGE";
      ]
  in
  let files =
    Git.local dir [ "ls-files"; "-v"; "--stage"; "-z" ]
    |> String.split_on_char '\000'
  in
  if List.exists (fun f -> String.starts_with ~prefix:"H 160000 " f) files then
    Fs.fail 714 "submodules are unsupported";
  let hidden = List.exists (fun f -> f <> "" && f.[0] <> 'H') files in
  let reported, name, changes =
    Git.working ?filters dir
      [
        "status";
        "--porcelain=v2";
        "--branch";
        "--no-ahead-behind";
        "-z";
        "--untracked-files=all";
        "--ignore-submodules=none";
      ]
    |> porcelain
  in
  (* Cross-check the symbolic ref. A branch can literally be named (detached). *)
  if reported <> oid || name <> Option.value ~default:"(detached)" branch then
    Fs.fail 715 "HEAD changed during inspection";
  let changes =
    if hidden && changes = [] then [ "hidden-index" ] else changes
  in
  { head; branch; dirty = changes <> []; busy; changes }

let inspect root workspace record (p : Project.project) =
  let dir = Filename.concat root p.path in
  Option.iter
    (fun (e : State.entry) ->
      if e.id <> p.id || e.path <> p.path || e.remote <> p.remote then
        Fs.fail 713 "recorded project path or remote changed")
    record;
  (match Ownership.inspect root p.path with
  | Blocked why -> Fs.fail 711 why
  | _ -> ());
  match (Fs.kind dir, record) with
  | None, _ -> Missing
  | Some Unix.S_DIR, Some e ->
      let filters = layout dir p.remote in
      State.check_marker dir workspace e;
      Present (observe ~filters dir)
  | _ ->
      Fs.fail 711 "unmanaged destination exists; move it safely before syncing"
