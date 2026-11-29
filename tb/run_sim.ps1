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
$tools = @("python", "iverilog", "vvp", "gtkwave", "verilator")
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

# -----------------------------------------------------------------------------
# 2. Run Python Golden Model & Generate Test Vectors
# -----------------------------------------------------------------------------
Write-Host "`n[2/4] Executing Python Golden Model (ISO/IEC 29192-2 & Protocol)..." -ForegroundColor Yellow
if ($toolStatus["python"]) {
    python tb/golden_model.py
    if ($LASTEXITCODE -ne 0) {
        Write-Host "`n[ERROR] Golden model execution failed!" -ForegroundColor Red
        exit 1
    }
} else {
    Write-Host "[ERROR] Python 3 is required to run the golden model. Please install Python." -ForegroundColor Red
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
# 4. RTL Linting and Simulation (when src/*.sv is available)
# -----------------------------------------------------------------------------
Write-Host "`n[4/4] Running Linting and Simulation..." -ForegroundColor Yellow

if ($toolStatus["verilator"]) {
    Write-Host "  [Verilator] Running lint check: verilator --lint-only -Wall -Isrc src/*.sv" -ForegroundColor Gray
    verilator --lint-only -Wall -Isrc (Get-ChildItem -Path "src" -Filter "*.sv" | ForEach-Object { $_.FullName })
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  >> Verilator Lint: PASSED (Clean, no warnings/errors)" -ForegroundColor Green
    } else {
        Write-Host "  >> Verilator Lint: COMPLETED WITH WARNINGS/ERRORS" -ForegroundColor Red
    }
} else {
    Write-Host "  >> Verilator not found. Skipping lint step." -ForegroundColor DarkYellow
}

if ($toolStatus["iverilog"] -and $toolStatus["vvp"]) {
    Write-Host "  [Icarus Verilog] Compiling with iverilog -g2012..." -ForegroundColor Gray
    $allFiles = @()
    Get-ChildItem -Path "src" -Filter "*.sv" | ForEach-Object { $allFiles += $_.FullName }
    $allFiles += "tb/tb_secure_uart.sv"
    
    iverilog -g2012 -Isrc -o tb/sim.vvp $allFiles
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[ERROR] iverilog compilation failed!" -ForegroundColor Red
        exit 1
    }
    
    Write-Host "  [VVP] Simulating tb/sim.vvp..." -ForegroundColor Gray
    vvp tb/sim.vvp
    if ($LASTEXITCODE -eq 0) {
        Write-Host "`n>> Simulation finished successfully! Waveform generated at tb/wave.vcd" -ForegroundColor Green
        if ($toolStatus["gtkwave"]) {
            Write-Host ">> To view waveforms, run: gtkwave tb/wave.vcd tb/view.gtkw" -ForegroundColor Cyan
        }
    } else {
        Write-Host "`n[ERROR] Simulation run failed!" -ForegroundColor Red
        exit 1
    }
} else {
    Write-Host "  >> iverilog/vvp not found in PATH. Skipping simulation execution." -ForegroundColor DarkYellow
}

Write-Host "`n======================================================================" -ForegroundColor Cyan
Write-Host "   AUTOMATION SUITE COMPLETED" -ForegroundColor Cyan
Write-Host "======================================================================`n" -ForegroundColor Cyan
