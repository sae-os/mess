type t =
  | Equal
  | Ahead of int
  | Behind of int
  | Diverged of int * int
  | Unknown

let compare dir head = function
  | None -> Unknown
  | Some pin when pin = head -> Equal
  | Some pin when not (Git.has_commit dir pin) -> Unknown
  | Some pin -> (
      let range = Oid.to_string head ^ "..." ^ Oid.to_string pin in
      match
        Git.local dir [ "rev-list"; "--left-right"; "--count"; range ]
        |> String.trim |> String.split_on_char '\t'
        |> List.map int_of_string_opt
      with
      | [ Some a; Some 0 ] -> Ahead a
      | [ Some 0; Some b ] -> Behind b
      | [ Some a; Some b ] -> Diverged (a, b)
      | _ -> Fs.fail 505 "invalid revision counts")
