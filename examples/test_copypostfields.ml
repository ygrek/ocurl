(* A failed [set_copypostfields] used to keep the previous post data, so a
   larger [set_postfieldsize] made libcurl read past its end. Now the post data
   is dropped, and the body comes from the read function. *)

let body = "12345678"

let rec find s sub i =
  if i + String.length sub > String.length s then None
  else if String.sub s i (String.length sub) = sub then Some i
  else find s sub (i + 1)

(* Accepts one request and answers with its body. *)
let serve listener =
  let fd, _ = Unix.accept listener in
  let chunk = Bytes.create 4096 in
  let rec read acc =
    match find acc "\r\n\r\n" 0 with
    | Some i when String.length acc >= i + 4 + String.length body ->
      String.sub acc (i + 4) (String.length body)
    | _ ->
      let n = Unix.read fd chunk 0 (Bytes.length chunk) in
      if n = 0 then acc else read (acc ^ Bytes.sub_string chunk 0 n)
  in
  let received = read "" in
  let reply =
    Printf.sprintf "HTTP/1.0 200 OK\r\nContent-Length: %d\r\n\r\n%s"
      (String.length received) received
  in
  ignore (Unix.write_substring fd reply 0 (String.length reply));
  Unix.close fd

let () =
  let open Curl in
  let listener = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0 in
  Unix.bind listener (Unix.ADDR_INET (Unix.inet_addr_loopback, 0));
  Unix.listen listener 1;
  let port =
    match Unix.getsockname listener with
    | Unix.ADDR_INET (_, port) -> port
    | Unix.ADDR_UNIX _ -> assert false
  in
  let server = Thread.create serve listener in
  let h = init () in
  set_url h (Printf.sprintf "http://127.0.0.1:%d/" port);
  set_postfields h "abc";
  (* libcurl refuses more than 8_000_000 bytes *)
  (match set_copypostfields h (String.make 8_000_001 'a') with
   | () -> failwith "set_copypostfields should fail"
   | exception CurlException _ -> ());
  let sent = ref false in
  set_readfunction h (fun _ -> if !sent then "" else (sent := true; body));
  set_postfieldsize h (String.length body);
  let response = Buffer.create 16 in
  set_writefunction h (fun s -> Buffer.add_string response s; String.length s);
  perform h;
  Thread.join server;
  cleanup h;
  Unix.close listener;
  if Buffer.contents response <> body then begin
    Printf.printf "E: server received %S\n" (Buffer.contents response);
    exit 1
  end;
  print_endline "ok"
