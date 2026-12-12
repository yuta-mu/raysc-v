@echo off
setlocal EnableDelayedExpansion

set "SCRIPT_DIR=%~dp0"
for %%I in ("%SCRIPT_DIR%..\..") do set "REPO_ROOT=%%~fI"

set "GROUP=%~1"
if "%GROUP%"=="" set "GROUP=all"
set "FORCE=%~2"
if "%FORCE%"=="" set "FORCE=0"
set "CLK_DIV=%~3"
if "%CLK_DIV%"=="" set "CLK_DIV=16"

set "GROUP_VALID=0"
if /i "%GROUP%"=="all"   set "GROUP_VALID=1"
if /i "%GROUP%"=="core"  set "GROUP_VALID=1"
if /i "%GROUP%"=="fast"  set "GROUP_VALID=1"
if /i "%GROUP%"=="vga"   set "GROUP_VALID=1"
if /i "%GROUP%"=="opt"   set "GROUP_VALID=1"
if /i "%GROUP%"=="mul"   set "GROUP_VALID=1"
if /i "%GROUP%"=="rv32i" set "GROUP_VALID=1"

if "%GROUP_VALID%"=="0" (
    echo Usage: %~nx0 [group=all] [force=0] [clk_div=16]
    echo   group:
    echo     all   - all 37 evaluation bitstreams ^(vga + opt + mul + rv32i^)
    echo     core  - 33 core evaluation bitstreams ^(vga + opt + mul, excluding rv32i^)
    echo     fast  - 10 quick-run Accel/VGA bitstreams ^(3 vga + 4 isect opt + 3 isect mul^)
    echo     vga   - 3 live-VGA bitstreams ^(comb1_VGA, comb0_VGA, pipe1_VGA^)
    echo     opt   - 20 -O0..-O3 optimization sweep bitstreams ^(5 pipe1 HW tiers^)
    echo     mul   - 10 multiplier/stall comparison bitstreams ^(-O3^)
    echo     rv32i - 4 RV32I -O0..-O3 bitstreams ^(software MUL/DIV^)
    echo   force: 0 = skip existing .bit ^(default^), 1 or force = rebuild all
    exit /b 1
)

set "FORCE_FLAG=0"
if /i "%FORCE%"=="1"     set "FORCE_FLAG=1"
if /i "%FORCE%"=="force" set "FORCE_FLAG=1"

pushd "%REPO_ROOT%"
if not exist "build\vivado_bit" mkdir "build\vivado_bit"

set /a BUILT=0
set /a SKIPPED=0
set /a FAILED=0

echo ======================================================================
echo [RaySC-V] Batch Bitstream Build ^(group=%GROUP%, force=%FORCE_FLAG%, clk_div=%CLK_DIV%^)
echo [RaySC-V] Status Log: build\vivado_bit\build_all_status.log
echo ======================================================================
>> "build\vivado_bit\build_all_status.log" echo [%DATE% %TIME%] [START] group=%GROUP% force=%FORCE_FLAG% clk_div=%CLK_DIV%

if /i "%GROUP%"=="all" (
    call :grp_vga
    call :grp_opt
    call :grp_mul
    call :grp_rv32i
) else if /i "%GROUP%"=="core" (
    call :grp_vga
    call :grp_opt
    call :grp_mul
) else if /i "%GROUP%"=="fast" (
    call :grp_vga
    call :grp_fast_isect
) else if /i "%GROUP%"=="vga" (
    call :grp_vga
) else if /i "%GROUP%"=="opt" (
    call :grp_opt
) else if /i "%GROUP%"=="mul" (
    call :grp_mul
) else if /i "%GROUP%"=="rv32i" (
    call :grp_rv32i
)

echo ======================================================================
echo [RaySC-V] Batch Complete: BUILT=%BUILT%, SKIPPED=%SKIPPED%, FAILED=%FAILED%
echo ======================================================================
>> "build\vivado_bit\build_all_status.log" echo [%DATE% %TIME%] [END] BUILT=%BUILT% SKIPPED=%SKIPPED% FAILED=%FAILED%

popd
if %FAILED% gtr 0 exit /b 1
exit /b 0

:grp_vga
call :build_one RV32IM_Zbb_C0_Accel_comb1_VGA build\eval_hex\zbb_isect_O3_vga.hex
call :build_one RV32IM_Zbb_C0_Accel_comb0_VGA build\eval_hex\zbb_isect_O3_vga.hex
call :build_one RV32IM_Zbb_C0_Accel_pipe1_VGA build\eval_hex\zbb_isect_O3_vga.hex
exit /b 0

:grp_fast_isect
call :build_one RV32IM_Zbb_C0_Accel_pipe1    build\eval_hex\zbb_isect_O0.hex
call :build_one RV32IM_Zbb_C0_Accel_pipe1    build\eval_hex\zbb_isect_O1.hex
call :build_one RV32IM_Zbb_C0_Accel_pipe1    build\eval_hex\zbb_isect_O2.hex
call :build_one RV32IM_Zbb_C0_Accel_pipe1    build\eval_hex\zbb_isect_O3.hex
call :build_one RV32IM_Zbb_C0_Accel_comb1    build\eval_hex\zbb_isect_O3.hex
call :build_one RV32IM_Zbb_C0_Accel_comb0    build\eval_hex\zbb_isect_O3.hex
call :build_one RV32IM_Zbb_C0_Accel_pipe1_q0 build\eval_hex\zbb_isect_O3.hex
exit /b 0

:grp_opt
call :build_one RV32IM_pipe1              build\eval_hex\im_off_O0.hex
call :build_one RV32IM_pipe1              build\eval_hex\im_off_O1.hex
call :build_one RV32IM_pipe1              build\eval_hex\im_off_O2.hex
call :build_one RV32IM_pipe1              build\eval_hex\im_off_O3.hex
call :build_one RV32IM_Zbb_pipe1          build\eval_hex\zbb_off_O0.hex
call :build_one RV32IM_Zbb_pipe1          build\eval_hex\zbb_off_O1.hex
call :build_one RV32IM_Zbb_pipe1          build\eval_hex\zbb_off_O2.hex
call :build_one RV32IM_Zbb_pipe1          build\eval_hex\zbb_off_O3.hex
call :build_one RV32IM_Zbb_MathOnly_pipe1 build\eval_hex\zbb_math_O0.hex
call :build_one RV32IM_Zbb_MathOnly_pipe1 build\eval_hex\zbb_math_O1.hex
call :build_one RV32IM_Zbb_MathOnly_pipe1 build\eval_hex\zbb_math_O2.hex
call :build_one RV32IM_Zbb_MathOnly_pipe1 build\eval_hex\zbb_math_O3.hex
call :build_one RV32IM_Zbb_C0_pipe1       build\eval_hex\zbb_rand_O0.hex
call :build_one RV32IM_Zbb_C0_pipe1       build\eval_hex\zbb_rand_O1.hex
call :build_one RV32IM_Zbb_C0_pipe1       build\eval_hex\zbb_rand_O2.hex
call :build_one RV32IM_Zbb_C0_pipe1       build\eval_hex\zbb_rand_O3.hex
call :build_one RV32IM_Zbb_C0_Accel_pipe1 build\eval_hex\zbb_isect_O0.hex
call :build_one RV32IM_Zbb_C0_Accel_pipe1 build\eval_hex\zbb_isect_O1.hex
call :build_one RV32IM_Zbb_C0_Accel_pipe1 build\eval_hex\zbb_isect_O2.hex
call :build_one RV32IM_Zbb_C0_Accel_pipe1 build\eval_hex\zbb_isect_O3.hex
exit /b 0

:grp_mul
call :build_one RV32IM_comb1                 build\eval_hex\im_off_O3.hex
call :build_one RV32IM_comb0                 build\eval_hex\im_off_O3.hex
call :build_one RV32IM_Zbb_comb1             build\eval_hex\zbb_off_O3.hex
call :build_one RV32IM_Zbb_comb0             build\eval_hex\zbb_off_O3.hex
call :build_one RV32IM_Zbb_C0_comb1          build\eval_hex\zbb_rand_O3.hex
call :build_one RV32IM_Zbb_C0_comb0          build\eval_hex\zbb_rand_O3.hex
call :build_one RV32IM_Zbb_C0_pipe1_q0       build\eval_hex\zbb_rand_O3.hex
call :build_one RV32IM_Zbb_C0_Accel_comb1    build\eval_hex\zbb_isect_O3.hex
call :build_one RV32IM_Zbb_C0_Accel_comb0    build\eval_hex\zbb_isect_O3.hex
call :build_one RV32IM_Zbb_C0_Accel_pipe1_q0 build\eval_hex\zbb_isect_O3.hex
exit /b 0

:grp_rv32i
call :build_one RV32I build\eval_hex\i_off_O0.hex
call :build_one RV32I build\eval_hex\i_off_O1.hex
call :build_one RV32I build\eval_hex\i_off_O2.hex
call :build_one RV32I build\eval_hex\i_off_O3.hex
exit /b 0

:build_one
set "CFG=%~1"
set "HEX_REL=%~2"
for %%F in ("%HEX_REL%") do set "HEX_STEM=%%~nF"
set "OUT_BIT=build\vivado_bit\!CFG!\!HEX_STEM!.bit"

if "!FORCE_FLAG!"=="0" if exist "!OUT_BIT!" (
    echo [SKIP] !OUT_BIT! ^(already exists^)
    >> "build\vivado_bit\build_all_status.log" echo [%DATE% %TIME%] [SKIP] !CFG! !HEX_REL! ^(!OUT_BIT!^)
    set /a SKIPPED+=1
    exit /b 0
)

echo [BUILD] !CFG! + !HEX_REL! ^(clk_div=%CLK_DIV%^)
call "%SCRIPT_DIR%build_bit.bat" "!CFG!" "!HEX_REL!" "%CLK_DIV%"
set "RC=!ERRORLEVEL!"
if "!RC!"=="0" (
    echo [PASS] !OUT_BIT!
    >> "build\vivado_bit\build_all_status.log" echo [%DATE% %TIME%] [PASS] !CFG! !HEX_REL! ^(!OUT_BIT!^)
    set /a BUILT+=1
) else (
    echo [FAIL rc=!RC!] !CFG! + !HEX_REL!
    >> "build\vivado_bit\build_all_status.log" echo [%DATE% %TIME%] [FAIL rc=!RC!] !CFG! !HEX_REL!
    set /a FAILED+=1
)
exit /b 0
