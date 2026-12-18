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

let changes raw =
  let flags = ref [] in
  let add x = if not (List.mem x !flags) then flags := x :: !flags in
  let rec loop = function
    | [] | [ "" ] -> List.sort String.compare !flags
    | line :: rest when String.length line >= 3 ->
        let xy = String.sub line 0 2 in
        (match xy with
        | "??" -> add "untracked"
        | "DD" | "AU" | "UD" | "UA" | "DU" | "AA" | "UU" -> add "conflict"
        | _ ->
            if line.[0] <> ' ' then add "staged";
            if line.[1] <> ' ' then add "modified");
        loop
          (if String.contains xy 'R' || String.contains xy 'C' then
             List.drop 1 rest
           else rest)
    | _ -> Fs.fail 505 "invalid Git status output"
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
  let changes =
    Git.working ?filters dir
      [
        "status";
        "--porcelain=v1";
        "-z";
        "--untracked-files=all";
        "--ignore-submodules=none";
      ]
    |> changes
  in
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
