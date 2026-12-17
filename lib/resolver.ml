let lookup dir source refname =
  match String.split_on_char '\n' (Git.advertised dir source refname) with
  | [ "" ] -> Fs.fail 620 ("missing reference " ^ refname)
  | [ line; "" ] -> (
      match String.split_on_char '\t' line with
      | [ s; name ] when name = refname -> (
          match Oid.parse s with
          | Some oid -> oid
          | None ->
              Fs.fail 623 "invalid or unsupported object ID (expected SHA-1)")
      | _ -> Fs.fail 620 "unexpected remote reference")
  | _ -> Fs.fail 620 "ambiguous or malformed remote response"

let with_session parent f =
  Fs.temporary parent (fun tmp ->
      let repositories = Hashtbl.create 16 in
      let repo url =
        match Hashtbl.find_opt repositories url with
        | Some dir -> dir
        | None ->
            let dir =
              Filename.concat tmp (string_of_int (Hashtbl.length repositories))
            in
            Unix.mkdir dir 0o700;
            Git.init_bare dir;
            Hashtbl.add repositories url dir;
            dir
      in
      let resolve (p : Project.project) =
        let source = Git.source p.remote in
        try
          match p.revision with
          | Branch b -> lookup tmp source ("refs/heads/" ^ b)
          | Tag tag ->
              let reference = "refs/tags/" ^ tag in
              let expected = lookup tmp source reference in
              Git.fetch_commit (repo p.remote) source ~reference ~expected
          | Commit reference ->
              let expected =
                match Oid.parse reference with
                | Some oid -> oid
                | None -> Fs.fail 623 "invalid commit ID"
              in
              let actual =
                Git.fetch_commit (repo p.remote) source ~reference ~expected
              in
              if actual <> expected then
                Fs.fail 624 "explicit object must itself be a commit";
              actual
        with Fs.Failure (code, msg) -> Fs.fail code (p.id ^ ": " ^ msg)
      in
      f resolve)
