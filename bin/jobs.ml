let parse ~code ~default args =
  let invalid () =
    Mess_core.Fs.fail code "expected one --jobs or -j value from 1 to 64"
  in
  let rec loop acc jobs = function
    | [] -> (Option.value ~default jobs, List.rev acc)
    | ("--jobs" | "-j") :: rest -> (
        match (jobs, rest) with
        | None, n :: tail
          when String.for_all (function '0' .. '9' -> true | _ -> false) n -> (
            match int_of_string_opt n with
            | Some j when j >= 1 && j <= 64 -> loop acc (Some j) tail
            | _ -> invalid ())
        | _ -> invalid ())
    | arg :: tail -> loop (arg :: acc) jobs tail
  in
  loop [] None args
