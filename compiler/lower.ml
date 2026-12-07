open Ir

(* 1 命令 -> 複数命令 への変換をプログラム全体に適用する *)
let apply_pass (f : instr -> instr list) (p : program) : program =
  let map_block b =
    let body = List.concat (List.map f b.body) in
    { b with body }
  in
  let map_func fn =
    { fn with blocks = List.map map_block fn.blocks }
  in
  { p with funcs = List.map map_func p.funcs }

(* Target.Math / 乱数 / アクセラレータ命令 の変換 *)
let lower_accel_instr (t : Target.t) (i : instr) : instr list =
  match i, t.accel with
  (* 変換できない命令のチェック *)
  | AccelSetSphere _, (Target.Off | Target.Math | Target.Rand) ->
      failwith "accel_set_sphere requires --accel=isect"
  | AccelHit _, (Target.Off | Target.Math | Target.Rand) ->
      failwith "accel_hit requires --accel=isect"
  | Supplier (AccelT, _), (Target.Off | Target.Math | Target.Rand) ->
      failwith "accel_t requires --accel=isect"
  | Consumer (Qseed, _), (Target.Off | Target.Math) ->
      failwith "qseed requires --accel=rand or --accel=isect"
  | Supplier ((Qrand | Qrands), _), (Target.Off | Target.Math) ->
      failwith "qrand/qrands require --accel=rand or --accel=isect"

  (* Target.Off : ハードウェア命令を標準ライブラリの関数呼び出しに変換 *)
  | Bin (QMul, d, a, b), Target.Off ->
      [Call ([d], "__qmul", [a; b])]
  | Un (QSqrt, d, a),Target.Off ->
      [Call ([d], "__sqrt", [a])]
  | Un (QRsqrt, d, a), Target.Off ->
      [Call ([d], "__rsqrt", [a])]
  | Un (QRcp, d, a), Target.Off ->
      [Call ([d], "__rcp", [a])]

  | _ -> [i]

(* Zbb 拡張命令の変換 *)
let lower_zbb_instr (t : Target.t) (i : instr) : instr list =
  if t.march = Target.Im_zbb then [i]
  else
    (* ハードウェア命令を標準ライブラリの関数呼び出しに変換 *)
    match i with
    | Bin (Andn, d, a, b) -> [Call ([d], "__andn", [a; b])]
    | Bin (Orn, d, a, b)  -> [Call ([d], "__orn", [a; b])]
    | Bin (Xnor, d, a, b) -> [Call ([d], "__xnor", [a; b])]
    | Bin (Max, d, a, b)  -> [Call ([d], "__max", [a; b])]
    | Bin (Maxu, d, a, b) -> [Call ([d], "__maxu", [a; b])]
    | Bin (Min, d, a, b)  -> [Call ([d], "__min", [a; b])]
    | Bin (Minu, d, a, b) -> [Call ([d], "__minu", [a; b])]
    | Un (Clz, d, a)      -> [Call ([d], "__clz", [a])]
    | Un (Sext_b, d, a)   -> [Call ([d], "__sext_b", [a])]
    | Un (Sext_h, d, a)   -> [Call ([d], "__sext_h", [a])]
    | _ -> [i]

(* M 拡張命令の変換 *)
let lower_m_instr (t : Target.t) (i : instr) : instr list =
  if t.march <> Target.I then [i]
  else
    match i with
    | Bin (Mul, d, a, b)   -> [Call ([d], "__mul", [a; b])]
    | Bin (Mulh, d, a, b)  -> [Call ([d], "__mulh", [a; b])]
    | Bin (Mulhsu, d, a, b) -> [Call ([d], "__mulhsu", [a; b])]
    | Bin (Mulhu, d, a, b) -> [Call ([d], "__mulhu", [a; b])]
    | Bin (Div, d, a, b)   -> [Call ([d], "__div", [a; b])]
    | Bin (Divu, d, a, b)  -> [Call ([d], "__divu", [a; b])]
    | Bin (Rem, d, a, b)   -> [Call ([d], "__rem", [a; b])]
    | Bin (Remu, d, a, b)  -> [Call ([d], "__remu", [a; b])]
    | _ -> [i]

(* プログラム全体の変換 *)
let run (t : Target.t) (p : program) : program =
  let p1 = apply_pass (lower_accel_instr t) p in
  let p2 = apply_pass (lower_zbb_instr t) p1 in
  let p3 = apply_pass (lower_m_instr t) p2 in
  p3

