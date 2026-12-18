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

let () =
  List.iter
    (fun jobs ->
      assert (Scheduler.map ~jobs Fun.id [] = []);
      let items = List.init 9 Fun.id in
      let large i = String.make (130000 + i) (Char.chr i) in
      assert (Scheduler.map ~jobs large items = List.map large items);
      match
        Scheduler.map ~jobs
          (fun i -> if i = 2 then Fs.fail 731 "fixture" else i)
          items
      with
      | exception Fs.Failure (731, "fixture") -> ()
      | _ -> failwith "worker error lost")
    [ 1; 2; 4; 8; 64 ];
  (match Scheduler.map ~jobs:2 (fun () -> Unix._exit 33) [ () ] with
  | exception Fs.Failure (760, _) -> ()
  | _ -> failwith "dead worker accepted");
  match Unix.waitpid [ Unix.WNOHANG ] (-1) with
  | exception Unix.Unix_error (Unix.ECHILD, _, _) -> ()
  | _ -> failwith "unreaped worker"
