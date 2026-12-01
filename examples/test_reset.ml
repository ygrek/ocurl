(* A transfer that fails after [reset] on a handle with an error buffer used to
   segfault: the error was written to the error buffer that [reset] dropped. *)

let () =
  let open Curl in
  let h = init () in
  set_errorbuffer h (ref "");
  reset h;
  set_url h "nosuch://x";
  (match perform h with
   | () -> failwith "perform should fail"
   | exception CurlException (CURLE_UNSUPPORTED_PROTOCOL, _, _) -> ());
  cleanup h;
  print_endline "ok"
