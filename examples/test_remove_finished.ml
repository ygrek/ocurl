(* [Multi.remove_finished] used to ignore a failure to remove the finished
   handle, and return it and drop the multi's reference anyway, while the
   handle stayed in the multi. Now it raises [Multi.CError].

   From libcurl 8.22.0, [remove_finished] called from a callback reads the
   finished message, but libcurl refuses to remove the handle. The test calls
   it from the write function of a second transfer, after the first finished. *)

let file_url path =
  let path = String.map (fun c -> if c = '\\' then '/' else c) path in
  if path.[0] = '/' then "file://" ^ path else "file:///" ^ path

let run m =
  while Curl.Multi.perform m > 0 do
    ignore (Curl.Multi.wait m)
  done

let () =
  (* before 8.22.0, libcurl either allows the remove or hides the message from
     callbacks *)
  let (major, minor, _) = (Curl.version_info ()).Curl.number in
  if (major, minor) < (8, 22) then begin
    print_endline "skipped: libcurl before 8.22.0";
    exit 0
  end;
  let path = Filename.temp_file "test_remove_finished" ".data" in
  let oc = open_out_bin path in
  output_string oc "data";
  close_out oc;
  let m = Curl.Multi.create () in
  let first = Curl.init () in
  Curl.set_url first (file_url path);
  Curl.set_writefunction first String.length;
  Curl.Multi.add m first;
  run m;
  let second = Curl.init () in
  Curl.set_url second (file_url path);
  let result = ref "not called" in
  Curl.set_writefunction second (fun s ->
    if !result = "not called" then
      result :=
        (match Curl.Multi.remove_finished m with
         | None -> "returned None"
         | Some _ -> "returned the handle"
         | exception Curl.Multi.CError _ -> "raised");
    String.length s);
  Curl.Multi.add m second;
  run m;
  Sys.remove path;
  if !result <> "raised" then begin
    Printf.printf "E: remove_finished from a callback: %s\n" !result;
    exit 1
  end;
  (* the first handle is still in the multi *)
  Curl.Multi.remove m first;
  Curl.Multi.remove m second;
  Curl.cleanup first;
  Curl.cleanup second;
  Curl.Multi.cleanup m;
  print_endline "ok"
