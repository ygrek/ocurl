(* A handle used to keep the multi's close-socket function after leaving the
   multi, so connections it opened later called that function. *)

(* A listener that never accepts: the kernel completes the connections in its
   backlog, so [CONNECT_ONLY] transfers to it succeed. *)
let listener = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0

let url =
  Unix.bind listener (Unix.ADDR_INET (Unix.inet_addr_loopback, 0));
  Unix.listen listener 10;
  match Unix.getsockname listener with
  | Unix.ADDR_INET (_, port) -> Printf.sprintf "http://127.0.0.1:%d/" port
  | Unix.ADDR_UNIX _ -> assert false

let check name leave =
  let m = Curl.Multi.create () in
  let multi_may_close = ref true in
  let calls = ref 0 in
  let stale = ref false in
  Curl.Multi.set_closesocket_function m (fun fd ->
    if !multi_may_close then incr calls else stale := true;
    Unix.close fd);
  let h = Curl.init () in
  Curl.set_url h url;
  Curl.set_connectonly h true;
  Curl.Multi.add m h;
  while Curl.Multi.perform m > 0 do
    ignore (Curl.Multi.wait m)
  done;
  leave m h;
  multi_may_close := false;
  (* opens a connection, which [cleanup] closes *)
  Curl.perform h;
  Curl.cleanup h;
  (* depending on the libcurl version, the multi closes its own connection here *)
  multi_may_close := true;
  Curl.Multi.cleanup m;
  if !stale then begin
    Printf.printf "E: %s: the multi's close-socket function was called after the handle left it\n" name;
    exit 1
  end;
  if !calls = 0 then begin
    Printf.printf "E: %s: the multi's close-socket function was never called\n" name;
    exit 1
  end

let () =
  check "remove" (fun m h -> Curl.Multi.remove m h);
  check "remove_finished" (fun m _ ->
    match Curl.Multi.remove_finished m with
    | Some _ -> ()
    | None -> failwith "no finished transfer");
  Unix.close listener;
  print_endline "ok"
