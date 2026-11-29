# =============================================================================
# Script: run_sim.ps1
# Description: Automated Linting & Simulation Runner for Windows PowerShell
# Tools: Python 3, Verilator, Icarus Verilog (iverilog + vvp), GTKWave
# Course: Aplikasi Sistem Digital (ACK3DAB3)
# Author: Aldi (Verification & FPGA Integration Lead)
# =============================================================================

$ErrorActionPreference = "Continue"

Write-Host "`n======================================================================" -ForegroundColor Cyan
Write-Host "   SECURE UART (PRESENT-80 CTR + CBC-MAC) AUTOMATION SUITE" -ForegroundColor Cyan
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
Write-Host "`n[2/4] Running Python Golden Model..." -ForegroundColor Yellow
if ($toolStatus["python"]) {
    python tb/golden_model.py
    if ($LASTEXITCODE -ne 0) {
        Write-Host "`n[ERROR] Golden model execution failed!" -ForegroundColor Red
        exit 1
    }
} else {
    Write-Host "[ERROR] Python is required to run the golden model. Please install Python." -ForegroundColor Red
    exit 1
}

# -----------------------------------------------------------------------------
# 3. Verilator Linting (if available)
# -----------------------------------------------------------------------------
Write-Host "`n[3/4] Running Verilator Linting..." -ForegroundColor Yellow
if ($toolStatus["verilator"]) {
    Write-Host "  Executing: verilator --lint-only -Wall -Isrc src/*.sv" -ForegroundColor Gray
    verilator --lint-only -Wall -Isrc src/present80_cipher.sv src/uart_rx.sv src/uart_tx.sv src/secure_uart_top.sv
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  >> Verilator Lint: PASSED (Clean, no warnings/errors)" -ForegroundColor Green
    } else {
        Write-Host "  >> Verilator Lint: COMPLETED WITH WARNINGS/ERRORS" -ForegroundColor Red
    }
} else {
    Write-Host "  >> Verilator not found. Skipping lint step." -ForegroundColor DarkYellow
    Write-Host "     (Install Verilator via MSYS2 or OSS CAD Suite to enable linting)" -ForegroundColor DarkGray
}

# -----------------------------------------------------------------------------
# 4. Icarus Verilog Compilation & VVP Simulation (if available)
# -----------------------------------------------------------------------------
Write-Host "`n[4/4] Running Icarus Verilog Simulation..." -ForegroundColor Yellow
if ($toolStatus["iverilog"] -and $toolStatus["vvp"]) {
    Write-Host "  Compiling with iverilog -g2012..." -ForegroundColor Gray
    iverilog -g2012 -Isrc -o tb/sim.vvp src/present80_cipher.sv src/uart_rx.sv src/uart_tx.sv src/secure_uart_top.sv tb/tb_secure_uart.sv
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[ERROR] iverilog compilation failed!" -ForegroundColor Red
        exit 1
    }
    
    Write-Host "  Simulating with vvp..." -ForegroundColor Gray
    vvp tb/sim.vvp
    if ($LASTEXITCODE -eq 0) {
        Write-Host "`n>> Simulation finished successfully! Waveform generated at tb/wave.vcd" -ForegroundColor Green
        if ($toolStatus["gtkwave"]) {
            Write-Host ">> To view waveforms, run: gtkwave tb/wave.vcd" -ForegroundColor Cyan
        }
    } else {
        Write-Host "`n[ERROR] Simulation run failed!" -ForegroundColor Red
        exit 1
    }
} else {
    Write-Host "  >> iverilog/vvp not found in PATH." -ForegroundColor DarkYellow
    Write-Host "     To install Icarus Verilog on Windows:" -ForegroundColor DarkGray
    Write-Host "       1. Download installer from: https://bleyer.org/icarus/" -ForegroundColor DarkGray
    Write-Host "       2. Or install via Chocolatey: choco install iverilog" -ForegroundColor DarkGray
    Write-Host "       3. Or install via Scoop: scoop install icarus-verilog" -ForegroundColor DarkGray
}

Write-Host "`n======================================================================" -ForegroundColor Cyan
Write-Host "   AUTOMATION SUITE COMPLETED" -ForegroundColor Cyan
Write-Host "======================================================================`n" -ForegroundColor Cyan
