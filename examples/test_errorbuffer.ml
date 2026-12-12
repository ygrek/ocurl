(* [set_errorbuffer] used to leave its buffer uninitialised. libcurl clears the
   buffer only when a transfer starts, so an error raised before the first
   transfer copied uninitialised memory into the [string ref].

   Fresh memory is often zero, which hides the bug. With MALLOC_PERTURB_, glibc
   fills the blocks it hands out with a non-zero byte, so the check runs in a
   child process with that variable set. *)

let check () =
  let open Curl in
  let h = init () in
  let buf = ref "" in
  set_errorbuffer h buf;
  (* Fails without a message. libcurl before 7.69.1 accepts it, and then
     nothing is copied. *)
  (match pause h [] with
   | () -> ()
   | exception CurlException (CURLE_BAD_FUNCTION_ARGUMENT, _, _) -> ());
  if !buf <> "" then failwith (Printf.sprintf "error buffer is %S" !buf);
  cleanup h

let () =
  match Sys.getenv_opt "MALLOC_PERTURB_" with
  | Some _ -> check ()
  | None ->
    let exe = Sys.executable_name in
    let env = Array.append [| "MALLOC_PERTURB_=90" |] (Unix.environment ()) in
    let pid =
      Unix.create_process_env exe [| exe |] env Unix.stdin Unix.stdout Unix.stderr
    in
    (match Unix.waitpid [] pid with
     | _, Unix.WEXITED 0 -> print_endline "ok"
     | _ -> failwith "check failed")
