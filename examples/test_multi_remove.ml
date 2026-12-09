(* [Multi.remove] used to drop the multi's reference to the handle whenever it
   was called, so the handle could be freed while still in use: after
   [remove_finished] had already dropped the reference, or when libcurl refused
   to remove the handle. Removing a handle twice never freed it. Now only a
   successful remove from the multi that holds the handle drops the reference.

   A handle collected without [cleanup] prints a leak line to stderr when it is
   freed. The tests count those lines to see when handles are freed. *)

let stderr_file = Filename.temp_file "test_multi_remove" ".stderr"

let () =
  let fd = Unix.openfile stderr_file [Unix.O_WRONLY; Unix.O_TRUNC] 0o600 in
  Unix.dup2 fd Unix.stderr;
  Unix.close fd

let leaks () =
  let ic = open_in stderr_file in
  let rec count n =
    match input_line ic with
    | line ->
      let leak = String.length line >= 12 && String.sub line 0 12 = "Curl: handle" in
      count (if leak then n + 1 else n)
    | exception End_of_file -> n
  in
  let n = count 0 in
  close_in ic;
  n

let check name ~freed f =
  let before = leaks () in
  f ();
  Gc.full_major ();
  let actual = leaks () - before in
  if actual <> freed then begin
    Printf.printf "E: %s: %d handles freed, expected %d\n" name actual freed;
    exit 1
  end

let new_handle () =
  let h = Curl.init () in
  Curl.set_url h "file:///dev/null";
  h

let run m =
  while Curl.Multi.perform m > 0 do
    ignore (Curl.Multi.wait m)
  done;
  match Curl.Multi.remove_finished m with
  | Some _ -> ()
  | None -> failwith "no finished transfer"

let () =
  let m = Curl.Multi.create () in
  let other = Curl.Multi.create () in

  check "remove" ~freed:1 (fun () ->
    let h = new_handle () in
    Curl.Multi.add m h;
    Curl.Multi.remove m h);

  check "remove twice" ~freed:1 (fun () ->
    let h = new_handle () in
    Curl.Multi.add m h;
    Curl.Multi.remove m h;
    Curl.Multi.remove m h);

  (* [remove_finished] returns another block for [h]. Collecting it must not
     free the handle, which [h] still points to. *)
  let h = new_handle () in
  check "remove after remove_finished" ~freed:0 (fun () ->
    Curl.Multi.add m h;
    run m;
    Curl.Multi.remove m h);
  Curl.cleanup h;

  (* [m] still holds the handle, so collecting [h] must not free it. *)
  check "remove from another multi" ~freed:0 (fun () ->
    let h = new_handle () in
    Curl.Multi.add m h;
    match Curl.Multi.remove other h with
    | () -> failwith "remove from another multi should raise"
    | exception Curl.Multi.CError _ -> ());

  Curl.Multi.cleanup m;
  Curl.Multi.cleanup other;
  Sys.remove stderr_file;
  print_endline "ok"
