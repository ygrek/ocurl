(* [get_private] used to return an invalid string when no private value was set. *)

let () =
  let open Curl in
  let h = init () in
  assert (get_private h = "");
  set_private h "x";
  assert (get_private h = "x");
  reset h;
  assert (get_private h = "");
  cleanup h;
  print_endline "ok"
