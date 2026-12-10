(* [Multi.remove] used to drop the multi's reference to the handle whenever it
   was called, so the handle could be freed while still in use: after
   [remove_finished] had already dropped the reference, or when libcurl refused
   to remove the handle. Removing a handle twice never freed it. Now only a
   successful remove from the multi that holds the handle, or [cleanup] of the
   handle, drops the reference.

   A handle collected without [cleanup] prints a leak line to stderr when it is
   freed. Each case runs in a child process with stderr redirected to a file,
   and the parent counts the leak lines to see how many handles were freed. *)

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

let rss () =
  let path = Printf.sprintf "/proc/%d/statm" (Unix.getpid ()) in
  match Scanf.Scanning.open_in path with
  | ch ->
    let n = Scanf.bscanf ch "%_d %d" (fun x -> 4 * 1024 * x) in
    Scanf.Scanning.close_in ch;
    Some n
  | exception Sys_error _ -> None

(* name, handles freed, case *)
let cases =
  [ "remove", 1, (fun m _ ->
      let h = new_handle () in
      Curl.Multi.add m h;
      Curl.Multi.remove m h);

    "remove twice", 1, (fun m _ ->
      let h = new_handle () in
      Curl.Multi.add m h;
      Curl.Multi.remove m h;
      Curl.Multi.remove m h);

    (* [remove_finished] returns another block for [h]. Collecting it must not
       free the handle, which [h] still points to. *)
    "remove after remove_finished", 0, (fun m _ ->
      let h = new_handle () in
      Curl.Multi.add m h;
      run m;
      Curl.Multi.remove m h;
      Gc.full_major ();
      Curl.cleanup h);

    (* [m] still holds the handle, so collecting [h] must not free it. *)
    "remove from another multi", 0, (fun m other ->
      let h = new_handle () in
      Curl.Multi.add m h;
      match Curl.Multi.remove other h with
      | () -> failwith "remove from another multi should raise"
      | exception Curl.Multi.CError _ -> ());

    (* A cleaned up handle prints no leak line, so this case measures memory
       instead, where it can. *)
    "cleanup in a multi", 0, (fun m _ ->
      let count = 50_000 in
      let leak () =
        for _ = 1 to count do
          let h = Curl.init () in
          Curl.Multi.add m h;
          Curl.cleanup h
        done;
        Gc.full_major ()
      in
      leak ();
      match rss () with
      | None -> ()
      | Some before ->
        leak ();
        match rss () with
        | None -> ()
        | Some after ->
          if after - before > count * 50 then begin
            Printf.printf "E: cleanup in a multi: RSS %d -> %d\n" before after;
            exit 1
          end);
  ]

let leak_lines file =
  let ic = open_in file in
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

let run_case (name, freed, _) =
  let file = Filename.temp_file "test_multi_remove" ".stderr" in
  let fd = Unix.openfile file [Unix.O_WRONLY; Unix.O_TRUNC] 0o600 in
  let pid =
    Unix.create_process Sys.executable_name [| Sys.executable_name; name |]
      Unix.stdin Unix.stdout fd
  in
  Unix.close fd;
  let status = snd (Unix.waitpid [] pid) in
  let actual = leak_lines file in
  Sys.remove file;
  match status with
  | Unix.WEXITED 0 when actual = freed -> true
  | Unix.WEXITED 0 ->
    Printf.printf "E: %s: %d handles freed, expected %d\n" name actual freed;
    false
  | _ ->
    Printf.printf "E: %s: child failed\n" name;
    false

let () =
  match Sys.argv with
  | [| _; name |] ->
    let _, _, case = List.find (fun (n, _, _) -> n = name) cases in
    let m = Curl.Multi.create () in
    let other = Curl.Multi.create () in
    case m other;
    Gc.full_major ();
    ignore (Sys.opaque_identity (m, other))
  | _ ->
    let ok = List.for_all Fun.id (List.map run_case cases) in
    if not ok then exit 1;
    print_endline "ok"
