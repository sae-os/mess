(* Exercise the same state codec at every intermediate checkout count.
   Exclude filesystem durability and Git from this CPU measurement. *)
open Mess_core

let () =
  let count = int_of_string Sys.argv.(1) in
  if not (List.mem count [ 10; 100; 1000 ]) then
    invalid_arg "expected 10, 100 or 1000";
  let w = "00000000-0000-4000-8000-000000000000" in
  let installed = Option.get (Oid.parse (String.make 40 'a')) in
  let encoded = ref 0. and decoded = ref 0. and bytes = ref 0 in
  let entries = ref [] in
  for i = 1 to count do
    let id = "p" ^ string_of_int i in
    let checkout = Printf.sprintf "00000000-0000-4000-8000-%012x" i in
    let entry =
      State.
        {
          id;
          path = "src/" ^ id;
          remote = "ssh://test@fixture.invalid/" ^ id;
          checkout;
          installed;
        }
    in
    let items = entry :: !entries in
    let start = Sys.time () in
    let data = State.encode w items in
    let mid = Sys.time () in
    entries := State.decode w data;
    let finish = Sys.time () in
    encoded := !encoded +. mid -. start;
    decoded := !decoded +. finish -. mid;
    bytes := !bytes + String.length data
  done;
  assert (List.length !entries = count);
  Printf.printf
    {|{"projects":%d,"bytes":%d,"encode_cpu":%.6f,"decode_cpu":%.6f}
|} count
    !bytes !encoded !decoded
