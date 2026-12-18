open Mess_core

let oid key = Option.get (Oid.parse (Sys.getenv key))

let () =
  Fs.temporary "." (fun dir ->
      let e =
        State.
          {
            id = "k";
            path = "src/k";
            remote = "ssh://git@fixture.invalid/repo";
            checkout = Config.uuid (Config.create ());
            installed = oid "FIRST";
          }
      in
      let dest = Checkout.destination dir e.path in
      Checkout.stage dest "workspace" e;
      assert (Git.has_commit dest (oid "SECOND"));
      let relation = Relation.compare dest in
      assert (relation e.installed None = Unknown);
      assert (relation e.installed (Some e.installed) = Equal);
      assert (relation e.installed (Some (oid "SECOND")) = Behind 1);
      assert (relation (oid "SECOND") (Some e.installed) = Ahead 1);
      assert (
        Git.local dest [ "rev-parse"; "--is-shallow-repository" ] = "false\n");
      Checkout.advance dest "workspace" { e with installed = oid "SECOND" };
      Checkout.advance dest "workspace" e)
