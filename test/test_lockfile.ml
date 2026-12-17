open Mess_core
open Lockfile

let () =
  let oid = Option.get (Oid.parse (String.make 40 'a')) in
  let pin id =
    {
      project =
        {
          id;
          path = id;
          remote = "https://host/repo";
          parent = None;
          revision = Branch "main";
        };
      oid;
    }
  in
  let lock =
    {
      workspace = "É \"OS\" \\";
      object_format = Sha1;
      pins = [ pin "b"; pin "a" ];
    }
  in
  let data = encode lock in
  let decoded = Result.get_ok (decode data) in
  assert (decoded.lock.pins = List.rev lock.pins);
  assert (encode decoded.lock = data);
  assert (String.ends_with ~suffix:"\n" data);
  assert (
    Result.is_error (decode (encode { lock with pins = [ pin "a"; pin "a" ] })));
  List.iter
    (fun input -> assert (Result.is_error (decode input)))
    [ "("; "(lock)"; String.make (max_bytes + 1) ' '; data ^ data ];
  assert (
    Result.is_ok
      (decode (String.make (max_bytes - String.length data) ' ' ^ data)));
  assert (Result.is_error (Parser.parse_with_limits ~bytes:50 ~tokens:2 "(a)"))
