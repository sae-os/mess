open Mess_core

let bad code s =
  match Parser.parse s with
  | Error e -> assert (e.code = code)
  | _ -> failwith "expected error"

let good s = Result.get_ok (Parser.parse s)

let () =
  (match good "; comment\r\n(a \"é;\\\"\\\\\" ())" with
  | {
   value =
     List
       [
         { value = Atom "a"; _ };
         { value = Quoted "é;\"\\"; _ };
         { value = List []; _ };
       ];
   span;
  } ->
      assert (span.start.line = 2)
  | _ -> failwith "AST");
  List.iter
    (fun (c, s) -> bad c s)
    [
      (1, ";\255");
      (2, "a\000");
      (3, "\"\\q\"");
      (5, "\"a");
      (50, "(");
      (51, "");
      (52, ")");
      (53, "a b");
    ];
  let check limit code generate =
    List.iter (fun n -> ignore (good (generate n))) [ limit - 1; limit ];
    bad code (generate (limit + 1))
  in
  check 128 54 (fun n -> String.make n '(' ^ String.make n ')');
  check 65536 4 (fun n -> "\"" ^ String.make n 'x' ^ "\"");
  check Lexer.max_bytes 7 (fun n -> "x" ^ String.make (n - 1) ' ');
  check 250000 6 (fun n ->
      "(" ^ String.concat " " (List.init (n - 2) (fun _ -> "x")) ^ ")");
  let rng = Random.State.make [| 42 |] in
  for _ = 1 to 2000 do
    let input =
      String.init (Random.State.int rng 200) (fun _ ->
          Char.chr (Random.State.int rng 256))
    in
    ignore (Parser.parse input)
  done
