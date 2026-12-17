open Mess_core

let () =
  let open Span in
  let p = advance origin 2 (Uchar.of_int 233) in
  assert (p.offset = 2 && p.column = 2);
  let q = advance p 1 (Uchar.of_char '\n') in
  assert (q.line = 2 && q.column = 1 && q.offset = 3);
  let d =
    Diagnostic.make
      ~secondary:(between origin p, "first")
      ~hint:"rename" 201 (between q q) "duplicate"
  in
  assert (
    Diagnostic.render ~file:"x" ~source:"é\nb" d
    = "error[E201]: duplicate\n\
      \  --> x:2:1\n\
      \   1 | é\n\
      \     | - first\n\
      \   2 | b\n\
      \     | ^\n\
       help: rename\n")
