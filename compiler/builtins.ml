open Ast

(* translate でどの IR に変換されるか *)
type builtin_kind =
  | B_Binop of Ir.binop
  | B_Unop of Ir.unop
  | B_Cast_q16
  | B_Cast_i32
  | B_Consumer of Ir.cons
  | B_Supplier of Ir.supp
  | B_AccelSetSphere
  | B_AccelHit

(* 組み込み関数の定義レコード *)
type builtin_def = {
  name : string;
  param_types : typ list;
  ret_type : typ;
  kind : builtin_kind;
}

(* 組み込み関数のマスタデータ *)
let all_builtins = [
  (* キャスト *)
  { name = "q16"; param_types = [I32]; ret_type = Q16; kind = B_Cast_q16 };
  { name = "i32"; param_types = [Q16]; ret_type = I32; kind = B_Cast_i32 };

  (* Volatile 命令 *)
  { name = "cycles"; param_types = [];    ret_type = I32; kind = B_Supplier Cycles };
  { name = "bprint"; param_types = [I32]; ret_type = Void;     kind = B_Consumer Bprint };
  { name = "qseed";  param_types = [I32]; ret_type = Void;     kind = B_Consumer Qseed };
  { name = "qrand";  param_types = [];    ret_type = Q16; kind = B_Supplier Qrand };
  { name = "qrands"; param_types = [];    ret_type = Q16; kind = B_Supplier Qrands };

  (* アクセラレータ命令 *)
  { name = "accel_set_sphere"; 
    param_types = [I32; Q16; Q16; Q16; Q16; Q16; I32]; 
    ret_type = Void; 
    kind = B_AccelSetSphere };
  { name = "accel_hit"; 
    param_types = [Q16; Q16; Q16; Q16; Q16; Q16; Q16; Q16]; 
    ret_type = I32; 
    kind = B_AccelHit };
  { name = "accel_t"; 
    param_types = []; 
    ret_type = Q16; 
    kind = B_Supplier AccelT };
]

(* ハードウェア二項演算命令のマスタデータ *)
let hw_binops : (string * Ir.binop) list = [
  ("add",    Add);
  ("sub",    Sub);
  ("xor",    Xor);
  ("or",     Or);
  ("and",    And);
  ("sll",    Sll);
  ("srl",    Srl);
  ("sra",    Sra);
  ("eq",     Eq);
  ("ne",     Ne);
  ("lt",     Lt);
  ("le",     Le);
  ("gt",     Gt);
  ("ge",     Ge);
  ("ltu",    Ltu);
  ("leu",    Leu);
  ("gtu",    Gtu);
  ("geu",    Geu);
  ("mul",    Mul);
  ("mulh",   Mulh);
  ("mulhsu", Mulhsu);
  ("mulhu",  Mulhu);
  ("div",    Div);
  ("divu",   Divu);
  ("rem",    Rem);
  ("remu",   Remu);
  ("andn",   Andn);
  ("orn",    Orn);
  ("xnor",   Xnor);
  ("max",    Max);
  ("maxu",   Maxu);
  ("min",    Min);
  ("minu",   Minu);
  ("qmul",   QMul);
]

(* ハードウェア単項演算命令のマスタデータ *)
let hw_unops : (string * Ir.unop) list = [
  ("neg",    Neg);
  ("not",    Not);
  ("clz",    Clz);
  ("sext_b", Sext_b);
  ("sext_h", Sext_h);
  ("qsqrt",  QSqrt);
  ("qrsqrt", QRsqrt);
  ("qrcp",   QRcp);
]

(* 名前から組み込み関数, ハードウェア命令を検索 *)
let lookup name =
  List.find_opt (fun b -> b.name = name) all_builtins
let lookup_hw_binop name = List.assoc_opt name hw_binops
let lookup_hw_unop  name = List.assoc_opt name hw_unops

(* 標準ライブラリ *)
let stdlib_source = {|
// Math -> Im

fn __qmul(a: q16, b: q16) -> q16 {
    let lo: q16;
    let hi: q16;

    lo = __hw_binop("mul", a, b);
    lo = __hw_binop("srl", lo, 16);
    hi = __hw_binop("mulh", a, b);
    hi = hi << 16;
    return lo | hi;
}

fn sqrt(a: q16) -> q16 {
    let raw: i32;
    let hi: i32;
    let lo: i32;
    let res: i32;
    let bit: i32;
    let cand: i32;
    let sq_lo: i32;
    let sq_hi: i32;

    raw = __any(a);
    if (raw <= 0) { return 0.0; }

    hi = raw >> 16;
    lo = raw << 16;
    res = 0;

    if (hi == 0) {
        bit = 0x00008000;
        while (bit != 0) {
            cand = res | bit;
            sq_lo = cand * cand;
            if (__hw_binop("geu", lo, sq_lo)) {
                res = cand;
            }
            bit = __hw_binop("srl", bit, 1);
        }
        return __any(res);
    }

    if (__hw_binop("srl", hi, 8) == 0) {
        bit = 0x00080000;
    } else {
        bit = 0x00800000;
    }

    while (bit != 0) {
        cand = res | bit;
        sq_lo = cand * cand;
        sq_hi = __hw_binop("mulh", cand, cand);
        if (sq_hi < hi || (sq_hi == hi && __hw_binop("geu", lo, sq_lo))) {
            res = cand;
        }
        bit = __hw_binop("srl", bit, 1);
    }
    return __any(res);
}

fn rsqrt(a: q16) -> q16 {
    let raw: i32;
    let bit: i32;
    let res: i32;
    let limit: i32;
    let cand: i32;
    let sq_lo: i32;
    let sq_hi: i32;
    let p_mid_lo: i32;
    let p_hi: i32;
    let mid: i32;
    let carry: i32;
    let top: i32;

    raw = __any(a);
    if (raw <= 0) { return 0.0; }

    if (__hw_binop("srl", raw, 16) != 0) {
        bit = 0x00010000;
    } else {
        if (__hw_binop("srl", raw, 8) != 0) {
            bit = 0x00100000;
        } else {
            bit = 0x01000000;
        }
    }

    res = 0;
    limit = 0x00010000;

    while (bit != 0) {
        cand = res | bit;
        sq_lo = cand * cand;
        sq_hi = __hw_binop("mulhu", cand, cand);
        p_mid_lo = __hw_binop("mulhu", sq_lo, raw);
        p_hi = __hw_binop("mulhu", sq_hi, raw);
        mid = sq_hi * raw + p_mid_lo;
        carry = __hw_binop("ltu", mid, p_mid_lo);
        top = p_hi + carry;

        if (top == 0) {
            if (__hw_binop("ltu", mid, limit)) {
                res = cand;
            } else {
                if (mid == limit && (sq_lo * raw) == 0) {
                    res = cand;
                }
            }
        }
        bit = __hw_binop("srl", bit, 1);
    }
    return __any(res);
}

fn rcp(a: q16) -> q16 {
    let raw: i32;
    let u: i32;
    let q: i32;

    raw = __any(a);
    if (raw == 0) { return __any(0x7FFFFFFF); }

    if (raw < 0) {
        u = -raw;
        if (__hw_binop("geu", 2, u)) {
            return __any(0x80000000);
        }
        q = __hw_binop("divu", -1, u);
        return __any(q ^ -1);
    }

    if (__hw_binop("geu", 2, raw)) {
        return __any(0x7FFFFFFF);
    }
    q = __hw_binop("divu", -raw, raw);
    return __any(q + 1);
}

// Im_zbb -> Im

fn min(a: i32, b: i32) -> i32 {
    if (a < b) { return a; } else { return b; }
}

fn max(a: i32, b: i32) -> i32 {
    if (a > b) { return a; } else { return b; }
}

fn qmin(a: q16, b: q16) -> q16 {
    if (a < b) { return a; } else { return b; }
}

fn qmax(a: q16, b: q16) -> q16 {
    if (a > b) { return a; } else { return b; }
}

fn andn(a: i32, b: i32) -> i32 {
    return a & (b ^ -1);
}

fn orn(a: i32, b: i32) -> i32 {
    return a | (b ^ -1);
}

fn xnor(a: i32, b: i32) -> i32 {
    return (a ^ b) ^ -1;
}

fn clz(x: i32) -> i32 {
    let n: i32;
    let y: i32;

    if (x == 0) { return 32; }
    n = 0;
    y = x;
    if (__hw_binop("srl", y, 16) == 0) { n = n + 16; y = y << 16; }
    if (__hw_binop("srl", y, 24) == 0) { n = n + 8;  y = y << 8;  }
    if (__hw_binop("srl", y, 28) == 0) { n = n + 4;  y = y << 4;  }
    if (__hw_binop("srl", y, 30) == 0) { n = n + 2;  y = y << 2;  }
    if (y >= 0) { n = n + 1; }
    return n;
}

fn qclz(x: q16) -> i32 {
    let raw: i32;
    raw = __any(x);
    return clz(raw);
}

fn qabs(x: q16) -> q16 {
    return qmax(x, -x);
}

fn qclamp(x: q16, min_val: q16, max_val: q16) -> q16 {
    return qmin(qmax(x, min_val), max_val);
}

// Im -> I

fn __mul(a: i32, b: i32) -> i32 {
    let res: i32;
    let multiplier: i32;
    let multiplicand: i32;

    if (__hw_binop("ltu", a, b)) {
        multiplier = a;
        multiplicand = b;
    } else {
        multiplier = b;
        multiplicand = a;
    }

    res = 0;
    while (multiplier != 0) {
        if ((multiplier & 1) != 0) {
            res = res + multiplicand;
        }
        multiplicand = multiplicand << 1;
        multiplier = __hw_binop("srl", multiplier, 1);
    }
    return res;
}

fn __mulhu(a: i32, b: i32) -> i32 {
    let a_lo: i32;
    let a_hi: i32;
    let b_lo: i32;
    let b_hi: i32;
    let p0: i32;
    let p1: i32;
    let p2: i32;
    let p3: i32;
    let mid1: i32;
    let carry1: i32;
    let mid2: i32;
    let carry2: i32;

    a_hi = __hw_binop("srl", a, 16);
    b_hi = __hw_binop("srl", b, 16);
    if (a_hi == 0 && b_hi == 0) { return 0; }

    a_lo = a & 0xFFFF;
    b_lo = b & 0xFFFF;
    p0 = __mul(a_lo, b_lo);

    if (a_hi == 0) {
        p1 = __mul(a_lo, b_hi);
        return __hw_binop("srl", p1 + __hw_binop("srl", p0, 16), 16);
    }
    if (b_hi == 0) {
        p2 = __mul(a_hi, b_lo);
        return __hw_binop("srl", p2 + __hw_binop("srl", p0, 16), 16);
    }

    p1 = __mul(a_lo, b_hi);
    p2 = __mul(a_hi, b_lo);
    p3 = __mul(a_hi, b_hi);

    mid1 = p1 + __hw_binop("srl", p0, 16);
    carry1 = 0;
    if (__hw_binop("ltu", mid1, p1)) { carry1 = 0x10000; }

    mid2 = mid1 + p2;
    carry2 = 0;
    if (__hw_binop("ltu", mid2, mid1)) { carry2 = 0x10000; }

    return p3 + __hw_binop("srl", mid2, 16) + carry1 + carry2;
}

fn __mulh(a: i32, b: i32) -> i32 {
    let hi: i32;

    hi = __mulhu(a, b);
    if (a < 0) { hi = hi - b; }
    if (b < 0) { hi = hi - a; }
    return hi;
}

fn __udiv_rem(n: i32, d: i32, is_rem: i32) -> i32 {
    let shift: i32;
    let d_shifted: i32;
    let bit: i32;
    let q: i32;
    let r: i32;

    if (d == 0) {
        if (is_rem != 0) { return n; } else { return -1; }
    }
    if (__hw_binop("ltu", n, d)) {
        if (is_rem != 0) { return n; } else { return 0; }
    }
    if (n == d) {
        if (is_rem != 0) { return 0; } else { return 1; }
    }

    shift = clz(d) - clz(n);
    d_shifted = d << shift;
    bit = 1 << shift;
    q = 0;
    r = n;
    while (bit != 0 && r != 0) {
        if (__hw_binop("geu", r, d_shifted)) {
            r = r - d_shifted;
            q = q | bit;
        }
        d_shifted = __hw_binop("srl", d_shifted, 1);
        bit = __hw_binop("srl", bit, 1);
    }
    if (is_rem != 0) { return r; } else { return q; }
}

fn __div(a: i32, b: i32) -> i32 {
    let neg: i32;
    let ua: i32;
    let ub: i32;
    let q: i32;

    if (b == 0) { return -1; }
    // INT32_MIN / -1 のオーバーフロー処理
    if (a == 0x80000000 && b == -1) { return 0x80000000; }

    neg = 0;
    ua = a;
    ub = b;
    if (ua < 0) { ua = -ua; neg = neg ^ 1; }
    if (ub < 0) { ub = -ub; neg = neg ^ 1; }

    q = __udiv_rem(ua, ub, 0);
    if (neg != 0) { return -q; } else { return q; }
}

fn __rem(a: i32, b: i32) -> i32 {
    let neg: i32;
    let ua: i32;
    let ub: i32;
    let r: i32;

    if (b == 0) { return a; }
    if (a == 0x80000000 && b == -1) { return 0; }

    neg = 0;
    ua = a;
    ub = b;
    if (ua < 0) { ua = -ua; neg = 1; }
    if (ub < 0) { ub = -ub; }

    r = __udiv_rem(ua, ub, 1);
    if (neg != 0) { return -r; } else { return r; }
}
|}
