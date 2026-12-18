let manifest = "manifest.sexp"

type t = string * string option

let create () =
  let bytes = Bytes.of_string (Fs.entropy 16) in
  let mask i keep bits =
    Bytes.set_uint8 bytes i (Bytes.get_uint8 bytes i land keep lor bits)
  in
  mask 6 15 64;
  mask 8 63 128;
  let hex = Digest.to_hex (Bytes.to_string bytes) in
  let id =
    String.concat "-"
      (List.map
         (fun (i, n) -> String.sub hex i n)
         [ (0, 8); (8, 4); (12, 4); (16, 4); (20, 12) ])
  in
  (id, None)

let bind (id, _) hash = (id, Some hash)
let binding (_, hash) = hash

let encode (id, hash) =
  match hash with
  | Some h ->
      Printf.sprintf
        {|(config (format 2) (workspace-id "%s") (manifest "manifest.sexp") (overrides "%s"))
|}
        id h
  | None ->
      Printf.sprintf
        "(config\n\
        \  (format 1)\n\
        \  (workspace-id \"%s\")\n\
        \  (manifest \"manifest.sexp\"))\n"
        id

let valid id =
  let hex = function 'a' .. 'f' | '0' .. '9' -> true | _ -> false in
  String.length id = 36
  && id.[14] = '4'
  && String.contains "89ab" id.[19]
  && String.split_on_char '-' id |> List.map String.length = [ 8; 4; 4; 4; 12 ]
  && String.for_all (fun c -> c = '-' || hex c) id

let decode source =
  let open Sexp in
  match Parser.parse source with
  | Ok
      {
        value =
          List
            [
              { value = Atom "config"; _ };
              {
                value =
                  List [ { value = Atom "format"; _ }; { value = Atom "2"; _ } ];
                _;
              };
              {
                value =
                  List
                    [
                      { value = Atom "workspace-id"; _ };
                      { value = Quoted id; _ };
                    ];
                _;
              };
              {
                value =
                  List
                    [
                      { value = Atom "manifest"; _ };
                      { value = Quoted "manifest.sexp"; _ };
                    ];
                _;
              };
              {
                value =
                  List
                    [ { value = Atom "overrides"; _ }; { value = Quoted h; _ } ];
                _;
              };
            ];
        _;
      }
    when valid id
         && String.length h = 64
         && String.for_all
              (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false)
              h ->
      (id, Some h)
  | Ok
      {
        value =
          List
            [
              { value = Atom "config"; _ };
              {
                value =
                  List
                    [
                      { value = Atom "format"; _ }; { value = Atom version; _ };
                    ];
                _;
              };
              {
                value =
                  List
                    [
                      { value = Atom "workspace-id"; _ };
                      { value = Quoted id; _ };
                    ];
                _;
              };
              {
                value =
                  List
                    [
                      { value = Atom "manifest"; _ }; { value = Quoted path; _ };
                    ];
                _;
              };
            ];
        _;
      } ->
      if version <> "1" then
        Fs.fail 451 "unsupported workspace format (expected 1)";
      if path <> manifest || not (valid id) then
        Fs.fail 450 "invalid workspace ID or manifest path";
      (id, None)
  | _ -> Fs.fail 450 "invalid .mess/config.sexp (expected config format 1 or 2)"

let uuid = fst
