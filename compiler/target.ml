type accel = Off | Math | Rand | Isect
type march = I | Im | Im_zbb
type stdlib_mode = Rq | Asm | Hybrid

type t = {
  accel : accel;
  march : march;
}

type stdlib_config = {
  target : t;
  mode_opt : stdlib_mode option;
  opt_level : int;
}

