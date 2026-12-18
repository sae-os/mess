open Mess_core

let seed = int_of_string Sys.argv.(1)
let iterations = int_of_string Sys.argv.(2)
let rng = Random.State.make [| seed |]
let pick n = Random.State.int rng n
let w = "00000000-0000-4000-8000-000000000000"

let mutate s =
  let data = Bytes.of_string s in
  Bytes.set data (pick (Bytes.length data)) (Char.chr (pick 256));
  Bytes.to_string data

let reject f =
  try ignore (f ()) with Fs.Failure ((450 | 451 | 750 | 751), _) -> ()

let () =
  if iterations < 1 || iterations > 1000000 then
    invalid_arg "iterations must be 1..1000000";
  Printf.printf "seed=%d iterations=%d\n%!" seed iterations;
  Fs.temporary "." (fun root ->
      Unix.mkdir (root ^ "/.mess") 0o700;
      let file = root ^ "/.mess/pending.sexp" in
      for i = 1 to iterations do
        let target = ref "reader" in
        try
          let bytes = String.init (pick 256) (fun _ -> Char.chr (pick 256)) in
          ignore (Lexer.scan bytes);
          ignore (Parser.parse bytes);
          ignore (Manifest.parse bytes);
          ignore (Lockfile.decode bytes);
          target := "manifest";
          let id = "p" ^ string_of_int (pick 1000000) in
          let project path =
            Printf.sprintf
              {|(project "%s" (parent "root") (path "%s") (remote "ssh://git@host/x") (branch "main"))|}
              id path
          in
          let parent =
            {|(project "root" (path "src") (remote "https://host/r") (branch "main"))|}
          in
          let source p =
            Printf.sprintf {|(workspace (format 1) (name "OS") %s %s)|} p parent
          in
          let valid = source (project ("src/" ^ id)) in
          let ws = Result.get_ok (Manifest.parse valid) in
          ignore (Manifest.parse (mutate valid));
          assert (
            Result.is_error (Manifest.parse (source (project ("../" ^ id)))));
          let select ps =
            Selection.projects [ id ] ps
            |> List.map (fun ((p : Project.project), implicit) ->
                (p.id, implicit))
          in
          let expected = [ ("root", true); (id, false) ] in
          assert (
            select ws.projects = expected
            && select (List.rev ws.projects) = expected);
          target := "lock";
          let oid =
            Option.get
              (Oid.parse (Digest.to_hex (Digest.string bytes) ^ "12345678"))
          in
          let pins =
            List.map (fun project -> Lockfile.{ project; oid }) ws.projects
          in
          let lock =
            Lockfile.encode { workspace = ws.name; object_format = Sha1; pins }
          in
          assert (
            Lockfile.encode (Result.get_ok (Lockfile.decode lock)).lock = lock);
          ignore (Lockfile.decode (mutate lock));
          target := "config";
          let config =
            Config.decode
              (Printf.sprintf
                 {|(config (format 1) (workspace-id "%s") (manifest "manifest.sexp"))|}
                 w)
          in
          assert (Config.decode (Config.encode config) = config);
          reject (fun () -> Config.decode (mutate (Config.encode config)));
          target := "state";
          let entry =
            State.
              {
                id;
                path = "src/" ^ id;
                remote = "ssh://git@host/x";
                checkout = w;
                installed = oid;
              }
          in
          let state = State.encode w [ entry ] in
          assert (State.decode w state = [ entry ]);
          reject (fun () -> State.decode w (mutate state));
          target := "pending";
          let pending =
            Printf.sprintf
              "(pending (format 1) (operation clone) (previous \"\")\n%s)\n"
              state
          in
          Out_channel.with_open_bin file (fun oc ->
              output_string oc (mutate pending));
          reject (fun () -> Pending.load root w)
        with ex ->
          Printf.eprintf "target=%s seed=%d iteration=%d\n%!" !target seed i;
          raise ex
      done)
