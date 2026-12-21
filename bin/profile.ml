open Mess_core

let extract args =
  let rec loop profile rest = function
    | [] -> (profile, List.rev rest)
    | "--profile" :: name :: tail when profile = None && Validate.valid_id name
      ->
        loop (Some name) rest tail
    | "--profile" :: _ -> Fs.fail 700 "expected one --profile NAME"
    | arg :: tail -> loop profile (arg :: rest) tail
  in
  loop None [] args
