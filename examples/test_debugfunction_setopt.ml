(* With verbose output, libcurl calls the debug function from inside some
   curl_easy_setopt calls, here to warn that the cookie file cannot be read.
   The callback used to wait for the runtime lock that setopt already held, so
   this hung, or aborted on OCaml 5 without threads. The test runs in a thread
   so that the runtime lock is in use. *)

let verbose_handle f =
  let h = Curl.init () in
  Curl.set_verbose h true;
  Curl.set_debugfunction h (fun _ _ _ -> f ());
  h

(* Calls the debug function from inside setopt. Returns false if libcurl cannot
   do that. *)
let reload_cookies h =
  match
    Curl.set_cookiefile h "/nonexistent/cookies";
    Curl.set_cookielist h "RELOAD"
  with
  | () -> true
  | exception (Curl.CurlException _ | Curl.NotImplemented _) -> false

let test () =
  let called = ref false in
  let h = verbose_handle (fun () -> called := true) in
  let supported = reload_cookies h in
  if not supported then print_endline "skipped: libcurl without cookie support"
  else if not !called then
    print_endline
      "skipped: debug function not called (libcurl before 7.39.0 or without verbose strings)"
  else begin
    (* The same from a callback, which took the lock that perform released. *)
    let inner = ref false in
    let h2 = verbose_handle (fun () -> inner := true) in
    let reloaded = ref false in
    let outer =
      verbose_handle (fun () ->
        if not !reloaded then begin
          reloaded := true;
          ignore (reload_cookies h2)
        end)
    in
    Curl.set_url outer "file:///nonexistent";
    (try Curl.perform outer with Curl.CurlException _ -> ());
    Curl.cleanup outer;
    Curl.cleanup h2;
    if not !inner then begin
      print_endline "E: debug function not called from a callback";
      exit 1
    end;
    print_endline "ok"
  end;
  Curl.cleanup h

let () =
  (* fail instead of hanging *)
  if not Sys.win32 then ignore (Unix.alarm 10);
  let thread =
    Thread.create (fun () ->
      try test () with e -> prerr_endline (Printexc.to_string e); exit 1) ()
  in
  Thread.join thread
