# =============================================================================
# Script: run_sim.ps1
# Description: Automated Verification & Simulation Runner for Windows PowerShell
# Role: Aldi (Verification & FPGA Integration Lead)
# Course: Aplikasi Sistem Digital (ACK3DAB3)
# =============================================================================

$ErrorActionPreference = "Continue"

Write-Host "`n======================================================================" -ForegroundColor Cyan
Write-Host "   SECURE UART (PRESENT-80 CTR + CBC-MAC) VERIFICATION SUITE" -ForegroundColor Cyan
Write-Host "   Role: Aldi (Verification & FPGA Integration Lead)" -ForegroundColor Cyan
Write-Host "======================================================================`n" -ForegroundColor Cyan

# -----------------------------------------------------------------------------
# 1. Check Tool Availability
# -----------------------------------------------------------------------------
Write-Host "[1/4] Checking EDA & Development Tools Availability..." -ForegroundColor Yellow
$tools = @("python", "iverilog", "vvp", "gtkwave")
$toolStatus = @{}

foreach ($tool in $tools) {
    $cmd = Get-Command $tool -ErrorAction SilentlyContinue
    if ($cmd) {
        $toolStatus[$tool] = $true
        Write-Host "  [OK]       $($tool.PadRight(10)) : FOUND ($($cmd.Source))" -ForegroundColor Green
    } else {
        $toolStatus[$tool] = $false
        Write-Host "  [MISSING]  $($tool.PadRight(10)) : NOT FOUND in PATH" -ForegroundColor DarkYellow
    }
}

# On Windows MSYS2, 'verilator' is a Perl wrapper script while 'verilator_bin.exe' is the native executable
$verilatorBin = Get-Command "verilator_bin" -ErrorAction SilentlyContinue
if (-not $verilatorBin) {
    $verilatorBin = Get-Command "verilator.exe" -ErrorAction SilentlyContinue
}
if ($verilatorBin) {
    $toolStatus["verilator"] = $true
    Write-Host "  [OK]       verilator  : FOUND ($($verilatorBin.Source))" -ForegroundColor Green
    if (-not $env:VERILATOR_ROOT) {
        $candidateRoot = Join-Path (Split-Path (Split-Path $verilatorBin.Source -Parent) -Parent) "share\verilator"
        if (Test-Path $candidateRoot) {
            $env:VERILATOR_ROOT = ($candidateRoot -replace '\\', '/')
        }
    }
} else {
    $toolStatus["verilator"] = $false
    Write-Host "  [MISSING]  verilator  : NOT FOUND in PATH" -ForegroundColor DarkYellow
}

# -----------------------------------------------------------------------------
# 2. Run Python Golden Model & Vector Generator
# -----------------------------------------------------------------------------
Write-Host "`n[2/4] Generating & Validating Test Vectors (ISO/IEC 29192-2 & 17B Protocol)..." -ForegroundColor Yellow
if ($toolStatus["python"]) {
    python tb/golden_model.py
    if ($LASTEXITCODE -ne 0) {
        Write-Host "`n[ERROR] golden_model.py execution failed!" -ForegroundColor Red
        exit 1
    }
    python tb/gen_vectors.py
    if ($LASTEXITCODE -ne 0) {
        Write-Host "`n[ERROR] gen_vectors.py execution failed!" -ForegroundColor Red
        exit 1
    }
} else {
    Write-Host "[ERROR] Python 3 is required to generate test vectors. Please install Python." -ForegroundColor Red
    exit 1
}

# -----------------------------------------------------------------------------
# 3. Check RTL Source Files in src/
# -----------------------------------------------------------------------------
Write-Host "`n[3/4] Checking RTL Source Files in 'src/'..." -ForegroundColor Yellow
$srcFiles = Get-ChildItem -Path "src" -Filter "*.sv" -ErrorAction SilentlyContinue

if ($null -eq $srcFiles -or $srcFiles.Count -eq 0) {
    Write-Host "  ----------------------------------------------------------------------" -ForegroundColor Magenta
    Write-Host "  [INFO] Folder 'src/' is currently empty (waiting for RTL from Alwi)." -ForegroundColor Magenta
    Write-Host "  [INFO] Verification suite (Golden Model & Testbench) is 100% READY." -ForegroundColor Magenta
    Write-Host "  [INFO] Simulation will automatically run as soon as 'src/*.sv' is added." -ForegroundColor Magenta
    Write-Host "  ----------------------------------------------------------------------" -ForegroundColor Magenta
    Write-Host "`n>> Verification environment setup completed successfully." -ForegroundColor Green
    exit 0
} else {
    Write-Host "  Found $($srcFiles.Count) SystemVerilog file(s) in 'src/':" -ForegroundColor Green
    foreach ($f in $srcFiles) {
        Write-Host "    - $($f.Name)" -ForegroundColor Gray
    }
}

# -----------------------------------------------------------------------------
# 4. RTL Linting and Simulation
# -----------------------------------------------------------------------------
Write-Host "`n[4/4] Running Linting and Simulation..." -ForegroundColor Yellow
$srcPaths = $srcFiles | ForEach-Object { $_.FullName }

if ($toolStatus["verilator"]) {
    Write-Host "  [Verilator] Running lint check on src/*.sv (top: secure_uart_top)..." -ForegroundColor Gray
    & $verilatorBin.Source --lint-only -Wall -Wno-DECLFILENAME --top-module secure_uart_top -Isrc $srcPaths
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  >> Verilator Lint (src): PASSED (0 warnings, 0 errors)" -ForegroundColor Green
    } else {
        Write-Host "  >> Verilator Lint (src): FAILED!" -ForegroundColor Red
        exit 1
    }

    if (Test-Path "fpga/fpga_wrapper.sv") {
        Write-Host "  [Verilator] Running lint check on fpga/fpga_wrapper.sv..." -ForegroundColor Gray
        & $verilatorBin.Source --lint-only -Wall -Wno-DECLFILENAME --top-module fpga_wrapper -Isrc $srcPaths "fpga/fpga_wrapper.sv"
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  >> Verilator Lint (fpga_wrapper): PASSED (0 warnings, 0 errors)" -ForegroundColor Green
        } else {
            Write-Host "  >> Verilator Lint (fpga_wrapper): FAILED!" -ForegroundColor Red
            exit 1
        }
    }
} else {
    Write-Host "  >> Verilator not found. Skipping lint step." -ForegroundColor DarkYellow
}

if ($toolStatus["iverilog"] -and $toolStatus["vvp"]) {
    Write-Host "  [Icarus Verilog] Compiling RTL + tb/tb_secure_uart.sv (-g2012)..." -ForegroundColor Gray
    $directOut = & iverilog -g2012 -Isrc -o tb/sim.vvp $srcPaths "tb/tb_secure_uart.sv" 2>&1
    if ($LASTEXITCODE -ne 0) {
        # Icarus Verilog 13.0 requires explicit statement form for enum ternary expressions.
        # Stage read-only copies into gitignored obj_dir/ivl_src without modifying src/.
        $stageDir = "obj_dir\ivl_src"
        New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
        $stagedPaths = @()
        foreach ($f in $srcFiles) {
            $raw = Get-Content $f.FullName -Raw
            $patched = $raw -replace '(\w+)\s*<=\s*(\w+)\s*\?\s*(\w+)\s*:\s*(\w+)\s*;', 'if ($2) $1 <= $3; else $1 <= $4;'
            $dest = Join-Path $stageDir $f.Name
            Set-Content -Path $dest -Value $patched -NoNewline
            $stagedPaths += $dest
        }
        $stageOut = & iverilog -g2012 -I$stageDir -o tb/sim.vvp $stagedPaths "tb/tb_secure_uart.sv" 2>&1
        $ivlExit = $LASTEXITCODE
        Remove-Item -Recurse -Force "obj_dir" -ErrorAction SilentlyContinue
        if ($ivlExit -ne 0) {
            $stageOut | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
            Write-Host "[ERROR] iverilog compilation failed!" -ForegroundColor Red
            exit 1
        }
    }

    Write-Host "  [VVP] Running self-checking testbench tb/sim.vvp..." -ForegroundColor Gray
    $simOutput = & vvp tb/sim.vvp 2>&1
    $vvpExit = $LASTEXITCODE
    $simOutput | ForEach-Object { Write-Host "$_" }

    if ($vvpExit -ne 0 -or ($simOutput -join "`n") -notmatch "ALL 4 TEST SCENARIOS PASSED SUCCESSFULLY") {
        Write-Host "`n[ERROR] Simulation failed or did not pass all scenarios!" -ForegroundColor Red
        exit 1
    }

    Write-Host "`n>> Simulation PASSED 100%! Waveform generated at tb/wave.vcd" -ForegroundColor Green
    if ($toolStatus["gtkwave"]) {
        Write-Host ">> To view waveforms, run: gtkwave tb/wave.vcd tb/view.gtkw" -ForegroundColor Cyan
    }
} else {
    Write-Host "  >> iverilog/vvp not found in PATH. Skipping simulation execution." -ForegroundColor DarkYellow
}

Write-Host "`n======================================================================" -ForegroundColor Cyan
Write-Host "   AUTOMATION SUITE COMPLETED" -ForegroundColor Cyan
Write-Host "======================================================================`n" -ForegroundColor Cyan
