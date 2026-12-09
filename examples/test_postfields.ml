(* libcurl reads [set_postfieldsize] bytes of post data. A size larger than the
   post data used to make libcurl read past its end. Now setting such post data
   raises [Invalid_argument], and setting such a size drops the post data, so
   the body comes from the read function. *)

let rec find s sub i =
  if i + String.length sub > String.length s then None
  else if String.sub s i (String.length sub) = sub then Some i
  else find s sub (i + 1)

let content_length headers =
  let key = "\r\ncontent-length:" in
  match find (String.lowercase_ascii headers) key 0 with
  | None -> 0
  | Some i ->
    let start = i + String.length key in
    let stop = String.index_from headers start '\r' in
    int_of_string (String.trim (String.sub headers start (stop - start)))

(* Accepts one request and answers with its body. *)
let serve listener =
  let fd, _ = Unix.accept listener in
  let chunk = Bytes.create 4096 in
  let rec read acc =
    let complete =
      match find acc "\r\n\r\n" 0 with
      | Some i ->
        let len = content_length (String.sub acc 0 (i + 2)) in
        if String.length acc >= i + 4 + len then Some (String.sub acc (i + 4) len)
        else None
      | None -> None
    in
    match complete with
    | Some body -> body
    | None ->
      let n = Unix.read fd chunk 0 (Bytes.length chunk) in
      if n = 0 then failwith "connection closed"
      else read (acc ^ Bytes.sub_string chunk 0 n)
  in
  let received = read "" in
  let reply =
    Printf.sprintf "HTTP/1.0 200 OK\r\nContent-Length: %d\r\n\r\n%s"
      (String.length received) received
  in
  ignore (Unix.write_substring fd reply 0 (String.length reply));
  Unix.close fd

let listener = Unix.socket Unix.PF_INET Unix.SOCK_STREAM 0

let url =
  Unix.bind listener (Unix.ADDR_INET (Unix.inet_addr_loopback, 0));
  Unix.listen listener 1;
  match Unix.getsockname listener with
  | Unix.ADDR_INET (_, port) -> Printf.sprintf "http://127.0.0.1:%d/" port
  | Unix.ADDR_UNIX _ -> assert false

(* Returns the body the server received after [configure h]. *)
let post configure =
  let open Curl in
  let server = Thread.create serve listener in
  let h = init () in
  set_url h url;
  configure h;
  let response = Buffer.create 16 in
  set_writefunction h (fun s -> Buffer.add_string response s; String.length s);
  perform h;
  Thread.join server;
  cleanup h;
  Buffer.contents response

let read_from body h =
  let sent = ref false in
  Curl.set_readfunction h (fun _ -> if !sent then "" else (sent := true; body))

let expect name expected actual =
  if actual <> expected then begin
    Printf.printf "E: %s: server received %S, expected %S\n" name actual expected;
    exit 1
  end

let expect_invalid_argument name f =
  let h = Curl.init () in
  Curl.set_postfieldsize h 8;
  (match f h "abc" with
   | () ->
     Printf.printf "E: %s should raise Invalid_argument\n" name;
     exit 1
   | exception Invalid_argument _ -> ());
  Curl.cleanup h

let () =
  let open Curl in
  expect_invalid_argument "set_postfields" set_postfields;
  expect_invalid_argument "set_copypostfields" set_copypostfields;
  expect "shorter size" "abc"
    (post (fun h -> set_postfieldsize h 3; set_postfields h "abcdef"));
  expect "larger size" "12345678"
    (post (fun h ->
       set_postfields h "abc";
       read_from "12345678" h;
       set_postfieldsize h 8));
  (* libcurl 7.65 and later refuses more than 8_000_000 bytes, and from 8.22
     keeps the previous post data when it does *)
  expect "failed set_copypostfields" "12345678"
    (post (fun h ->
       set_postfields h "abc";
       (try set_copypostfields h (String.make 8_000_001 'a')
        with CurlException _ -> ());
       read_from "12345678" h;
       set_postfieldsizelarge h 8L));
  Unix.close listener;
  print_endline "ok"
