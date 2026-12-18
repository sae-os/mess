open Mess_core

let () =
  Git.available ();
  List.iter
    (fun url ->
      match Git.source url with
      | exception Fs.Failure (500, _) -> ()
      | _ -> failwith url)
    [
      "--help"; "file:///tmp/x"; "ext::x"; "https://user:password@example.org/x";
    ];
  Fs.temporary "." (fun dir ->
      Unix.putenv "HOME" (Unix.realpath dir);
      Unix.putenv "GIT_CONFIG_GLOBAL" "/dev/null";
      Unix.putenv "GIT_CONFIG_NOSYSTEM" "1";
      let git args =
        let r = Process.run "git" ([ "-C"; dir ] @ args) in
        if r.status <> Unix.WEXITED 0 then failwith r.stderr
      in
      git [ "init"; "-b"; "main" ];
      Fs.write (dir ^ "/a") "x";
      git [ "add"; "a" ];
      git
        [
          "-c";
          "user.name=Test";
          "-c";
          "user.email=test@example.org";
          "-c";
          "commit.gpgSign=false";
          "commit";
          "-m";
          "init";
        ];
      git [ "branch"; "other" ];
      git [ "update-ref"; "refs/tags/main"; "HEAD" ];
      assert (snd (Git.inspect dir) = Some "main");
      let src = Git.source dir in
      let dest = dir ^ "/clone ; space" in
      Git.clone src ~reference:(Some "other") dest;
      assert (snd (Git.inspect dest) = Some "other");
      assert (List.mem "a" (Git.tracked dest));
      Git.exclude_metadata dest;
      Git.exclude_metadata dest;
      assert (Git.ignored dest ".mess"))
