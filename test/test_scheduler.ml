open Mess_core

let () =
  Fs.temporary "." (fun root ->
      let job n =
        ( string_of_int n,
          fun () -> Fs.write (Filename.concat root (string_of_int n)) "done" )
      in
      assert (Scheduler.run ~jobs:2 (List.init 5 job) = Ok ());
      assert (Array.length (Sys.readdir root) = 5);
      let fail = ("bad", fun () -> Fs.fail 731 "test") in
      List.iter
        (fun jobs ->
          assert (Scheduler.run ~jobs [ fail ] = Error ("bad", 731, "test")))
        [ 1; 4 ])
