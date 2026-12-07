type accel = Off | Math | Rand | Isect
type march = I | Im | Im_zbb
type stdlib_mode = Auto | Rq | Asm

type t = {
  accel : accel;
  march : march;
}

type stdlib_config = {
  target : t;
  mode : stdlib_mode;
  opt_level : int;
  do_inline : bool;
}

