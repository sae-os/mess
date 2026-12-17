type action =
  | Clone
  | Advance
  | Keep
  | Protect of string
  | Block of int * string
  | Orphan

let decide record target observation =
  match (observation, record) with
  | Inventory.Missing, _ -> Clone
  | Present _, None -> Block (711, "unmanaged checkout")
  | Present s, Some e -> (
      let why =
        match s.branch with
        | Some b -> Some ("local branch " ^ b)
        | None when s.head <> e.State.installed ->
            Some "unexpected detached commit; preserve it with Git"
        | None when s.dirty -> Some "local changes"
        | None -> None
      in
      if s.busy then Block (720, "Git operation in progress")
      else
        match (s.head = target, why) with
        | true, None -> Keep
        | true, Some msg -> Protect msg
        | false, Some msg ->
            Block
              ( (if s.branch = None && s.head <> e.installed then 722 else 721),
                msg )
        | false, None -> Advance)
