open Mess_core
open Ownership

let () =
  List.iter
    (fun p -> assert (conflict [ p ] "src/a" = Some p))
    [ "src"; "src/a"; "src/a/foo" ];
  assert (conflict [ "src/ab"; "src/aaa" ] "src/a" = None);
  Fs.temporary "." (fun root ->
      assert (inspect root "src/a" = Clear);
      Unix.mkdir (root ^ "/src") 0o700;
      assert (inspect root "src" = Clear);
      Fs.write (root ^ "/src/a") "local";
      assert (inspect root "src" = Occupied);
      assert (inspect root "src/a" = Occupied);
      Unix.symlink "src" (root ^ "/link");
      List.iter
        (fun path ->
          match inspect root path with Blocked _ -> () | _ -> failwith path)
        [ "src/a/b"; "link"; "link/a" ])
