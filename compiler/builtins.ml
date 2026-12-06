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

  (* zbb 命令 *)
  { name = "min";  param_types = [I32; I32]; ret_type = I32; kind = B_Binop Min };
  { name = "max";  param_types = [I32; I32]; ret_type = I32; kind = B_Binop Max };
  { name = "qmin"; param_types = [Q16; Q16]; ret_type = Q16; kind = B_Binop Min };
  { name = "qmax"; param_types = [Q16; Q16]; ret_type = Q16; kind = B_Binop Max };
  { name = "andn"; param_types = [I32; I32]; ret_type = I32; kind = B_Binop Andn };
  { name = "orn";  param_types = [I32; I32]; ret_type = I32; kind = B_Binop Orn };
  { name = "xnor"; param_types = [I32; I32]; ret_type = I32; kind = B_Binop Xnor };
  { name = "clz";  param_types = [I32];     ret_type = I32; kind = B_Unop Clz };
  { name = "qclz"; param_types = [Q16];     ret_type = I32; kind = B_Unop Clz };

  (* custom-0 命令 *)
  { name = "sqrt"; param_types = [Q16]; ret_type = Q16; kind = B_Unop QSqrt };
  { name = "rsqrt"; param_types = [Q16]; ret_type = Q16; kind = B_Unop QRsqrt };
  { name = "rcp"; param_types = [Q16]; ret_type = Q16; kind = B_Unop QRcp };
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
let stdlib = {|
fn qabs(x: q16) -> q16 {
    return qmax(x, -x);
}

fn qclamp(x: q16, min_val: q16, max_val: q16) -> q16 {
    return qmin(qmax(x, min_val), max_val);
}
|}

let stdlib_math_to_im_zbb = {|
fn __qmul(a: i32, b: i32) -> i32 {
    let lo: i32;
    let hi: i32;

    lo = a * b;
    lo = __hw_binop("srl", lo, 16);
    hi = __hw_binop("mulh", a, b);
    hi = hi << 16;
    return lo | hi;
}

fn __sqrt(a: i32) -> i32 {
    let hi: i32;
    let lo: i32;
    let res: i32;
    let bit: i32;
    let cand: i32;
    let sq_lo: i32;
    let sq_hi: i32;

    if (a <= 0) { return 0; }

    bit = 1 << (23 - __hw_binop("srl", clz(a), 1));
    hi = a >> 16;
    lo = a << 16;
    res = 0;

    if (hi == 0) {
        while (bit != 0) {
            cand = res | bit;
            sq_lo = cand * cand;
            if (__hw_binop("geu", lo, sq_lo)) {
                res = cand;
            }
            bit = __hw_binop("srl", bit, 1);
        }
        return res;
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
    return res;
}

fn __rsqrt(a: i32) -> i32 {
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

    if (a <= 0) { return 0; }

    bit = 1 << __hw_binop("srl", clz(a) + 17, 1);
    res = 0;
    limit = 0x00010000;

    while (bit != 0) {
        cand = res | bit;
        sq_lo = cand * cand;
        sq_hi = __hw_binop("mulhu", cand, cand);
        p_mid_lo = __hw_binop("mulhu", sq_lo, a);
        p_hi = __hw_binop("mulhu", sq_hi, a);
        mid = sq_hi * a + p_mid_lo;
        carry = __hw_binop("ltu", mid, p_mid_lo);
        top = p_hi + carry;

        if (top == 0) {
            if (__hw_binop("ltu", mid, limit)) {
                res = cand;
            } else {
                if (mid == limit && (sq_lo * a) == 0) {
                    res = cand;
                }
            }
        }
        bit = __hw_binop("srl", bit, 1);
    }
    return res;
}

fn __rcp(a: i32) -> i32 {
    let u: i32;
    let q: i32;

    if (a == 0) { return 0x7FFFFFFF; }

    if (a < 0) {
        u = -a;
        if (__hw_binop("geu", 2, u)) {
            return 0x80000000;
        }
        q = __hw_binop("divu", -1, u);
        return q ^ -1;
    }

    if (__hw_binop("geu", 2, a)) {
        return 0x7FFFFFFF;
    }
    q = __hw_binop("divu", -a, a);
    return q + 1;
}
|}

let stdlib_math_to_im = {|
fn __qmul(a: i32, b: i32) -> i32 {
    let lo: i32;
    let hi: i32;

    lo = a * b;
    lo = __hw_binop("srl", lo, 16);
    hi = __hw_binop("mulh", a, b);
    hi = hi << 16;
    return lo | hi;
}

fn __sqrt(a: i32) -> i32 {
    let hi: i32;
    let lo: i32;
    let res: i32;
    let bit: i32;
    let cand: i32;
    let sq_lo: i32;
    let sq_hi: i32;

    if (a <= 0) { return 0; }

    hi = a >> 16;
    lo = a << 16;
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
        return res;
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
    return res;
}

fn __rsqrt(a: i32) -> i32 {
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

    if (a <= 0) { return 0; }

    if (__hw_binop("srl", a, 16) != 0) {
        bit = 0x00010000;
    } else {
        if (__hw_binop("srl", a, 8) != 0) {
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
        p_mid_lo = __hw_binop("mulhu", sq_lo, a);
        p_hi = __hw_binop("mulhu", sq_hi, a);
        mid = sq_hi * a + p_mid_lo;
        carry = __hw_binop("ltu", mid, p_mid_lo);
        top = p_hi + carry;

        if (top == 0) {
            if (__hw_binop("ltu", mid, limit)) {
                res = cand;
            } else {
                if (mid == limit && (sq_lo * a) == 0) {
                    res = cand;
                }
            }
        }
        bit = __hw_binop("srl", bit, 1);
    }
    return res;
}

fn __rcp(a: i32) -> i32 {
    let u: i32;
    let q: i32;

    if (a == 0) { return 0x7FFFFFFF; }

    if (a < 0) {
        u = -a;
        if (__hw_binop("geu", 2, u)) {
            return 0x80000000;
        }
        q = __hw_binop("divu", -1, u);
        return q ^ -1;
    }

    if (__hw_binop("geu", 2, a)) {
        return 0x7FFFFFFF;
    }
    q = __hw_binop("divu", -a, a);
    return q + 1;
}
|}

let stdlib_math_to_i = {|
fn __qmul(a: i32, b: i32) -> i32 {
    let neg: i32;
    let ua: i32;
    let ub: i32;
    let a_hi: i32;
    let a_lo: i32;
    let b_hi: i32;
    let b_lo: i32;
    let p0: i32;
    let q: i32;

    if (a == 0 || b == 0) { return 0; }

    neg = 0;
    ua = a;
    ub = b;
    if (ua < 0) { ua = -ua; neg = neg ^ 1; }
    if (ub < 0) { ub = -ub; neg = neg ^ 1; }

    a_hi = __hw_binop("srl", ua, 16);
    a_lo = ua & 0xFFFF;
    b_hi = __hw_binop("srl", ub, 16);
    b_lo = ub & 0xFFFF;

    p0 = 0;
    q = 0;
    if (a_lo != 0 && b_lo != 0) {
        p0 = a_lo * b_lo;
        q = __hw_binop("srl", p0, 16);
    }
    if (a_hi != 0 && b_lo != 0) {
        q = q + a_hi * b_lo;
    }
    if (a_lo != 0 && b_hi != 0) {
        q = q + a_lo * b_hi;
    }
    if (a_hi != 0 && b_hi != 0) {
        q = q + ((a_hi * b_hi) << 16);
    }

    if (neg != 0) {
        if ((p0 & 0xFFFF) != 0) { return q ^ -1; }
        return -q;
    }
    return q;
}

fn __sqrt(a: i32) -> i32 {
    let z: i32;
    let x: i32;
    let rem: i32;
    let root: i32;
    let trial: i32;
    let n: i32;

    if (a <= 0) { return 0; }

    z = clz(a);
    x = a << (z & 30);
    rem = __hw_binop("srl", x, 30) - 1;
    root = 1;
    x = x << 2;

    n = 15 - __hw_binop("srl", z, 1);
    while (n > 0) {
        rem = (rem << 2) | __hw_binop("srl", x, 30);
        x = x << 2;
        root = root << 1;
        trial = (root << 1) | 1;
        if (rem >= trial) {
            rem = rem - trial;
            root = root | 1;
        }
        n = n - 1;
    }

    n = 8;
    while (n > 0) {
        rem = rem << 2;
        root = root << 1;
        trial = (root << 1) | 1;
        if (rem >= trial) {
            rem = rem - trial;
            root = root | 1;
        }
        n = n - 1;
    }
    return root;
}

fn __rsqrt(a: i32) -> i32 {
    let z: i32;
    let d: i32;
    let r: i32;
    let s: i32;
    let h: i32;
    let q_hi: i32;
    let q_lo: i32;
    let bit: i32;
    let x: i32;
    let rem: i32;
    let root: i32;
    let trial: i32;
    let n: i32;

    if (a <= 0) { return 0; }
    if (a == 1) { return 0x01000000; }

    z = clz(a);
    d = a << z;
    if (d == 0x80000000) {
        if ((z & 1) != 0) {
            return 1 << __hw_binop("srl", 17 + z, 1);
        }
        return __hw_binop("srl", 0x00B504F3, 15 - __hw_binop("srl", z, 1));
    }

    r = (1 << (32 - z)) - a;

    if (z <= 15) {
        s = 16 + z;
        q_lo = 1 << s;
        bit = __hw_binop("srl", q_lo, 1);
        while (bit != 0) {
            r = r << 1;
            if (__hw_binop("geu", r, a)) {
                r = r - a;
                q_lo = q_lo | bit;
            }
            bit = __hw_binop("srl", bit, 1);
        }

        x = q_lo << ((31 - s) & 30);
        rem = __hw_binop("srl", x, 30) - 1;
        root = 1;
        x = x << 2;
        n = __hw_binop("srl", s, 1);
        while (n > 0) {
            rem = (rem << 2) | __hw_binop("srl", x, 30);
            x = x << 2;
            root = root << 1;
            trial = (root << 1) | 1;
            if (rem >= trial) {
                rem = rem - trial;
                root = root | 1;
            }
            n = n - 1;
        }
        return root;
    }

    h = z - 16;
    q_hi = 1 << h;
    bit = __hw_binop("srl", q_hi, 1);
    while (bit != 0) {
        r = r << 1;
        if (__hw_binop("geu", r, a)) {
            r = r - a;
            q_hi = q_hi | bit;
        }
        bit = __hw_binop("srl", bit, 1);
    }

    q_lo = 0;
    bit = 0x80000000;
    while (bit != 0) {
        r = r << 1;
        if (__hw_binop("geu", r, a)) {
            r = r - a;
            q_lo = q_lo | bit;
        }
        bit = __hw_binop("srl", bit, 1);
    }

    x = q_hi << ((31 - h) & 30);
    rem = __hw_binop("srl", x, 30) - 1;
    root = 1;
    x = x << 2;
    n = __hw_binop("srl", h, 1);
    while (n > 0) {
        rem = (rem << 2) | __hw_binop("srl", x, 30);
        x = x << 2;
        root = root << 1;
        trial = (root << 1) | 1;
        if (rem >= trial) {
            rem = rem - trial;
            root = root | 1;
        }
        n = n - 1;
    }

    x = q_lo;
    n = 16;
    while (n > 0) {
        rem = (rem << 2) | __hw_binop("srl", x, 30);
        x = x << 2;
        root = root << 1;
        trial = (root << 1) | 1;
        if (rem >= trial) {
            rem = rem - trial;
            root = root | 1;
        }
        n = n - 1;
    }
    return root;
}

fn __rcp(a: i32) -> i32 {
    let u: i32;
    let z: i32;
    let d: i32;
    let r: i32;
    let q: i32;
    let bit: i32;

    if (a == 0) { return 0x7FFFFFFF; }

    u = a;
    if (a < 0) { u = -a; }

    if (__hw_binop("geu", 2, u)) {
        if (a < 0) { return 0x80000000; }
        return 0x7FFFFFFF;
    }

    z = clz(u);
    d = u << z;
    if (d == 0x80000000) {
        q = 1 << (z + 1);
        if (a < 0) { return -q; }
        return q;
    }

    q = 1 << z;
    r = -d;
    d = __hw_binop("srl", d, 1);
    bit = __hw_binop("srl", q, 1);
    while (bit != 0) {
        if (r >= d) {
            r = r - d;
            q = q | bit;
        }
        d = __hw_binop("srl", d, 1);
        bit = __hw_binop("srl", bit, 1);
    }

    if (a < 0) { return q ^ -1; }
    return q;
}
|}

let stdlib_im_zbb_to_i = {|
fn __andn(a: i32, b: i32) -> i32 {
    return a & (b ^ -1);
}

fn __orn(a: i32, b: i32) -> i32 {
    return a | (b ^ -1);
}

fn __xnor(a: i32, b: i32) -> i32 {
    return (a ^ b) ^ -1;
}

fn __max(a: i32, b: i32) -> i32 {
    if (a > b) { return a; } else { return b; }
}

fn __maxu(a: i32, b: i32) -> i32 {
    if (__hw_binop("gtu", a, b)) { return a; } else { return b; }
}

fn __min(a: i32, b: i32) -> i32 {
    if (a < b) { return a; } else { return b; }
}

fn __minu(a: i32, b: i32) -> i32 {
    if (__hw_binop("ltu", a, b)) { return a; } else { return b; }
}

fn __clz(x: i32) -> i32 {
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

fn __sext_b(a: i32) -> i32 {
    return (a << 24) >> 24;
}

fn __sext_h(a: i32) -> i32 {
    return (a << 16) >> 16;
}
|}

let stdlib_im_to_i = {|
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

fn __mulhsu(a: i32, b: i32) -> i32 {
    let hi: i32;

    hi = __mulhu(a, b);
    if (a < 0) { hi = hi - b; }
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

fn __divu(a: i32, b: i32) -> i32 {
    return __udiv_rem(a, b, 0);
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

fn __remu(a: i32, b: i32) -> i32 {
    return __udiv_rem(a, b, 1);
}
|}

(* アセンブリ版の標準ライブラリ *)
let runtime_math_to_im_zbb = {|
.globl __q16_sqrt
__q16_sqrt:
blez a0, .L_sqrt_zero
clz t0, a0
srli t0, t0, 1
li t2, 23
sub t2, t2, t0
li t0, 1
sll t0, t0, t2
srai a1, a0, 16
slli t6, a0, 16
li t1, 0
beqz a1, .L_sqrt_small
.L_sqrt_loop:
or t3, t1, t0
mul t4, t3, t3
mulh t5, t3, t3
blt t5, a1, .L_sqrt_accept
bgt t5, a1, .L_sqrt_next
bltu t6, t4, .L_sqrt_next
.L_sqrt_accept:
mv t1, t3
.L_sqrt_next:
srli t0, t0, 1
bnez t0, .L_sqrt_loop
mv a0, t1
jalr x0, ra, 0
.L_sqrt_small:
or t3, t1, t0
mul t4, t3, t3
bltu t6, t4, .L_sqrt_small_next
mv t1, t3
.L_sqrt_small_next:
srli t0, t0, 1
bnez t0, .L_sqrt_small
mv a0, t1
jalr x0, ra, 0
.L_sqrt_zero:
li a0, 0
jalr x0, ra, 0

.globl __q16_rsqrt
__q16_rsqrt:
blez a0, .L_rsqrt_zero
clz t0, a0
addi t0, t0, 17
srli t0, t0, 1
li t1, 1
sll t1, t1, t0
mv a1, a0
li a0, 0
lui t2, 0x10
.L_rsqrt_loop:
or t3, a0, t1
mul t4, t3, t3
mulhu t5, t3, t3
mulhu t6, t4, a1
mulhu a2, t5, a1
mul t5, t5, a1
add t5, t5, t6
sltu t6, t5, t6
add t6, a2, t6
bnez t6, .L_rsqrt_branch
bgeu t5, t2, .L_rsqrt_branch
.L_rsqrt_store:
mv a0, t3
.L_rsqrt_next:
srli t1, t1, 1
bnez t1, .L_rsqrt_loop
jalr x0, ra, 0
.L_rsqrt_branch:
bne t5, t2, .L_rsqrt_next
bnez t6, .L_rsqrt_next
mul t4, t4, a1
beqz t4, .L_rsqrt_store
j .L_rsqrt_next
.L_rsqrt_zero:
li a0, 0
jalr x0, ra, 0

.globl __q16_rcp
__q16_rcp:
beqz a0, .L_rcp_max
bltz a0, .L_rcp_neg
li t0, 2
bgeu t0, a0, .L_rcp_max
neg t1, a0
divu a0, t1, a0
addi a0, a0, 1
jalr x0, ra, 0
.L_rcp_neg:
neg t1, a0
li t0, 2
lui a0, 0x80000
bgeu t0, t1, .L_rcp_ret
li a0, -1
divu a0, a0, t1
not a0, a0
jalr x0, ra, 0
.L_rcp_max:
lui a0, 0x80000
addi a0, a0, -1
.L_rcp_ret:
jalr x0, ra, 0
|}

let runtime_math_to_im = {|
.globl __q16_sqrt
__q16_sqrt:
blez a0, .L_sqrt_zero
srai a1, a0, 16
slli t6, a0, 16
li t1, 0
beqz a1, .L_sqrt_small_init
srli t2, a1, 8
li t0, 0x00080000
beqz t2, .L_sqrt_loop
li t0, 0x00800000
.L_sqrt_loop:
or t3, t1, t0
mul t4, t3, t3
mulh t5, t3, t3
blt t5, a1, .L_sqrt_accept
bgt t5, a1, .L_sqrt_next
bltu t6, t4, .L_sqrt_next
.L_sqrt_accept:
mv t1, t3
.L_sqrt_next:
srli t0, t0, 1
bnez t0, .L_sqrt_loop
mv a0, t1
jalr x0, ra, 0
.L_sqrt_small_init:
li t0, 0x00008000
.L_sqrt_small_loop:
or t3, t1, t0
mul t4, t3, t3
bltu t6, t4, .L_sqrt_small_next
mv t1, t3
.L_sqrt_small_next:
srli t0, t0, 1
bnez t0, .L_sqrt_small_loop
mv a0, t1
jalr x0, ra, 0
.L_sqrt_zero:
li a0, 0
jalr x0, ra, 0

.globl __q16_rsqrt
__q16_rsqrt:
blez a0, .L_rsqrt_zero
srli t0, a0, 16
lui t1, 0x10
bnez t0, .L_rsqrt_init
srli t0, a0, 8
lui t1, 0x100
bnez t0, .L_rsqrt_init
lui t1, 0x1000
.L_rsqrt_init:
mv a1, a0
li a0, 0
lui t2, 0x10
.L_rsqrt_loop:
or t3, a0, t1
mul t4, t3, t3
mulhu t5, t3, t3
mulhu t6, t4, a1
mulhu a2, t5, a1
mul t5, t5, a1
add t5, t5, t6
sltu t6, t5, t6
add t6, a2, t6
bnez t6, .L_rsqrt_branch
bgeu t5, t2, .L_rsqrt_branch
.L_rsqrt_store:
mv a0, t3
.L_rsqrt_next:
srli t1, t1, 1
bnez t1, .L_rsqrt_loop
jalr x0, ra, 0
.L_rsqrt_branch:
bne t5, t2, .L_rsqrt_next
bnez t6, .L_rsqrt_next
mul t4, t4, a1
beqz t4, .L_rsqrt_store
j .L_rsqrt_next
.L_rsqrt_zero:
li a0, 0
jalr x0, ra, 0

.globl __q16_rcp
__q16_rcp:
beqz a0, .L_rcp_max
bltz a0, .L_rcp_neg
li t0, 2
bgeu t0, a0, .L_rcp_max
neg t1, a0
divu a0, t1, a0
addi a0, a0, 1
jalr x0, ra, 0
.L_rcp_neg:
neg t1, a0
li t0, 2
lui a0, 0x80000
bgeu t0, t1, .L_rcp_ret
li a0, -1
divu a0, a0, t1
not a0, a0
jalr x0, ra, 0
.L_rcp_max:
lui a0, 0x80000
addi a0, a0, -1
.L_rcp_ret:
jalr x0, ra, 0
|}

let runtime_im_zbb_to_i = {|
.globl __min
__min:
blt a0, a1, .L_min_ret
mv a0, a1
.L_min_ret:
jalr x0, ra, 0

.globl __max
__max:
bge a0, a1, .L_max_ret
mv a0, a1
.L_max_ret:
jalr x0, ra, 0

.globl __minu
__minu:
bltu a0, a1, .L_minu_ret
mv a0, a1
.L_minu_ret:
jalr x0, ra, 0

.globl __maxu
__maxu:
bgeu a0, a1, .L_maxu_ret
mv a0, a1
.L_maxu_ret:
jalr x0, ra, 0

.globl __andn
__andn:
not a1, a1
and a0, a0, a1
jalr x0, ra, 0

.globl __orn
__orn:
not a1, a1
or a0, a0, a1
jalr x0, ra, 0

.globl __xnor
__xnor:
xor a0, a0, a1
not a0, a0
jalr x0, ra, 0

.globl __sext_b
__sext_b:
slli a0, a0, 24
srai a0, a0, 24
jalr x0, ra, 0

.globl __sext_h
__sext_h:
slli a0, a0, 16
srai a0, a0, 16
jalr x0, ra, 0

.globl __clz
__clz:
beqz a0, .L_clz_zero
li t0, 0
srli t1, a0, 16
bnez t1, .L_clz_8
addi t0, t0, 16
slli a0, a0, 16
.L_clz_8:
srli t1, a0, 24
bnez t1, .L_clz_4
addi t0, t0, 8
slli a0, a0, 8
.L_clz_4:
srli t1, a0, 28
bnez t1, .L_clz_2
addi t0, t0, 4
slli a0, a0, 4
.L_clz_2:
srli t1, a0, 30
bnez t1, .L_clz_1
addi t0, t0, 2
slli a0, a0, 2
.L_clz_1:
bltz a0, .L_clz_done
addi t0, t0, 1
.L_clz_done:
mv a0, t0
jalr x0, ra, 0
.L_clz_zero:
li a0, 32
jalr x0, ra, 0
|}

let runtime_im_to_i = {|
|}
