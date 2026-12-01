(* Using a multi handle after [cleanup] used to segfault. Now [cleanup] again
   does nothing, and anything else raises [Multi.Error]. *)

let () =
  let open Curl in
  let m = Multi.create () in
  Multi.cleanup m;
  Multi.cleanup m;
  let h = init () in
  List.iter (fun (name, f) ->
      match f () with
      | () -> failwith (name ^ " should raise")
      | exception Multi.Error _ -> ())
    [ "add", (fun () -> Multi.add m h);
      "perform", (fun () -> ignore (Multi.perform m));
      "wait", (fun () -> ignore (Multi.wait m));
      "remove_finished", (fun () -> ignore (Multi.remove_finished m));
      "timeout", (fun () -> ignore (Multi.timeout m));
      "set_timer_function", (fun () -> Multi.set_timer_function m ignore);
      "setopt", (fun () -> Multi.setopt m (CURLMOPT_MAXCONNECTS 1)) ];
  cleanup h;
  print_endline "ok"
