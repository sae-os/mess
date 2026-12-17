let parse_with_limits ~bytes ~tokens source =
  let open Lexer in
  let fail code span msg = Error (Diagnostic.make code span msg) in
  let rec read depth stack root = function
    | [] -> (
        match (stack, root) with
        | (span, _) :: _, _ -> fail 50 span "unclosed list"
        | [], None ->
            fail 51
              (Span.between Span.origin Span.origin)
              "expected an expression"
        | [], Some tree -> Ok tree)
    | { kind; span } :: rest -> (
        let add value span stack depth =
          let expr = Sexp.{ value; span } in
          match stack with
          | [] -> read depth [] (Some expr) rest
          | (s, xs) :: tail -> read depth ((s, expr :: xs) :: tail) root rest
        in
        match (kind, stack) with
        | Close, [] -> fail 52 span "unexpected closing parenthesis"
        | _ when Option.is_some root -> fail 53 span "trailing expression"
        | Open, _ when depth >= 128 -> fail 54 span "nesting exceeds 128 lists"
        | Open, _ -> read (depth + 1) ((span, []) :: stack) root rest
        | Close, (s, xs) :: tail ->
            add
              (List (List.rev xs))
              (Span.between s.start span.stop)
              tail (depth - 1)
        | Atom a, _ -> add (Atom a) span stack depth
        | Quoted a, _ -> add (Quoted a) span stack depth)
  in
  Result.bind (scan_with_limits ~bytes ~tokens source) (fun (tokens, _) ->
      read 0 [] None tokens)

let parse = parse_with_limits ~bytes:Lexer.max_bytes ~tokens:250000
