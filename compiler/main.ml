let parse_lexbuf fname lexbuf =
  lexbuf.Lexing.lex_curr_p <- { lexbuf.Lexing.lex_curr_p with Lexing.pos_fname = fname };
  try Parser.program Lexer.token lexbuf with
  | Lexer.Error msg -> prerr_endline msg; exit 1
  | Parsing.Parse_error ->
      let p = Lexing.lexeme_start_p lexbuf in
      Printf.eprintf "%s:%d:%d: syntax error\n" fname p.Lexing.pos_lnum
        (p.Lexing.pos_cnum - p.Lexing.pos_bol + 1);
      exit 1

let () =
  let input_file = ref "" in
  let output_file = ref "" in
  let opt_level = ref 0 in
  let accel_mode = ref "off" in
  let march_mode = ref "rv32im" in
  let dump_ir = ref false in
  let inline_flag = ref false in
  let fold_flag = ref false in
  let regalloc_flag = ref false in
  let stdlib_mode = ref "" in

  let speclist = [
    ("-o", Arg.Set_string output_file, "Output assembly file (.s)");
    ("-O0", Arg.Unit (fun () -> opt_level := 0), "Optimization level 0");
    ("-O1", Arg.Unit (fun () -> opt_level := 1), "Optimization level 1");
    ("-O2", Arg.Unit (fun () -> opt_level := 2), "Optimization level 2");
    ("-O3", Arg.Unit (fun () -> opt_level := 3), "Optimization level 3");
    ("--accel", Arg.Set_string accel_mode, "Accelerator mode (off|math|rand|isect)");
    ("--march", Arg.Set_string march_mode, "Target architecture (rv32i|rv32im|rv32im_zbb)");
    ("--dump-ir", Arg.Set dump_ir, "Print the IR to stdout");
    ("--inline", Arg.Set inline_flag, "Inline all function calls");
    ("--fold", Arg.Set fold_flag, "Constant folding / propagation");
    ("--regalloc", Arg.Set regalloc_flag, "Linear-scan register allocation");
    ("--stdlib", Arg.Set_string stdlib_mode, "Standard library implementation (rq|asm|hybrid)");
  ] in

  Arg.parse speclist (fun f -> input_file := f) "Usage: rayqc <input.rq> -o <output.s>";

  if !input_file = "" || !output_file = "" then begin
    prerr_endline "Error: input and output files are required";
    exit 1
  end;

  (*モード(最適化より前に決める)*)
  let accel = match !accel_mode with
    | "off" -> Target.Off
    | "math" -> Target.Math
    | "rand" -> Target.Rand
    | "isect" -> Target.Isect
    | _ -> prerr_endline ("Unknown accelerator mode: " ^ !accel_mode); exit 1
  in
  let march = match !march_mode with
    | "rv32i" -> Target.I
    | "rv32im" -> Target.Im
    | "rv32im_zbb" -> Target.Im_zbb
    | _ -> prerr_endline ("Unknown target architecture: " ^ !march_mode); exit 1
  in
  let target = { Target.accel; Target.march } in
  let do_inline = !inline_flag || !opt_level >= 1 in
  let do_fold = !fold_flag || !opt_level >= 1 in
  let do_regalloc = !regalloc_flag || !opt_level >= 2 in
  let do_o3 = !opt_level >= 3 in 
  let mode_opt = match !stdlib_mode with
    | "" -> None
    | "rq" -> Some Target.Rq
    | "asm" -> Some Target.Asm
    | "hybrid" -> Some Target.Hybrid
    | _ -> prerr_endline ("Unknown stdlib mode: " ^ !stdlib_mode); exit 1
  in

  (* モードに合わせた標準ライブラリを構成 *)
  let stdlib = Builtins.make_stdlib { Target.target; mode_opt; opt_level = !opt_level } in
  (* 標準ライブラリとユーザーコードを別々にパース *)
  let stdlib_ast = parse_lexbuf "<stdlib>" (Lexing.from_string stdlib.rq) in
  let ch = open_in !input_file in
  let user_ast = parse_lexbuf !input_file (Lexing.from_channel ch) in
  close_in ch;

  (* 意味解析 *)
  let ctx =
    try Semant.analyze ~stdlib:stdlib_ast ~runtime_sigs:stdlib.Builtins.sigs user_ast with
    | Semant.Error msg -> prerr_endline ("semantic error: " ^ msg); exit 1
  in

  (* IR 生成 *)
  let ir =
    try Translate.compile ctx with
    | Semant.Error msg -> prerr_endline ("semantic error: " ^ msg); exit 1
  in

  let merge_all ir =
    { ir with Ir.funcs = List.map Inline.merge_blocks ir.Ir.funcs }
  in
  let opt_once ir =
    let ir = if do_fold then Fold.run ir else ir in
    let ir = if do_o3 then Strength.run ir else ir in
    let ir = if do_o3 then Fold.run ir else ir in
    let ir = if do_o3 then Cse.run ir else ir in
    let ir = if do_o3 then Fold.run ir else ir in
    let ir = if do_inline || do_fold || do_o3 then Dce.run ir else ir in
    if do_inline || do_fold || do_o3 then merge_all ir else ir
  in
  let ir =
    if do_inline then
      let ir = if do_fold then Fold.run ir else ir in
      (* どこからも来ないブロック(Ret [])を展開の前に消す *)
      Inline.run ~prune:false { ir with Ir.funcs = List.map Dce.remove_unreachable ir.Ir.funcs }
    else ir
  in

  (* Lower 前に定数畳み込みと 2 の冪乗算のシフト化を行う *)
  let ir = if do_fold then Fold.run ir else ir in
  let ir = if do_o3 then Strength.run ir else ir in
  let ir = if do_o3 then Fold.run ir else ir in
  let ir = if do_inline || do_fold || do_o3 then merge_all (Dce.run ir) else ir in

  (* Lower *)
  let ir =
    try Lower.run target ir with
    | Failure msg -> prerr_endline msg; exit 1
  in
  let ir = if do_inline then Inline.run ~prune:true ir
           else Dce.remove_unused_funcs ir in
  let ir = opt_once ir in
  let ir = if do_o3 then opt_once ir else ir in

  if !dump_ir then Ir.dump_program stdout ir;   (* --dump-ir のときは IR を表示 *)

  (* コード生成 *)
  let asm =
    try Emitter.emit_program ~regalloc:do_regalloc ~opt3:do_o3 ~runtime_asm:stdlib.Builtins.asm ir with
    | Failure msg -> prerr_endline msg; exit 1    (* frame too large など *)
  in
  let out = open_out !output_file in
  output_string out asm;
  close_out out

