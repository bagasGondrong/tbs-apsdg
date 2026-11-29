#!/usr/bin/env bash
# =============================================================================
# Script: run_sim.sh
# Description: Automated Linting & Simulation Runner for Linux/Bash/WSL/macOS
# Tools: Python 3, Verilator, Icarus Verilog (iverilog + vvp), GTKWave
# Course: Aplikasi Sistem Digital (ACK3DAB3)
# Author: Aldi (Verification & FPGA Integration Lead)
# =============================================================================

set -e

# ANSI Color Codes
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

echo -e "\n${CYAN}======================================================================${NC}"
echo -e "${CYAN}   SECURE UART (PRESENT-80 CTR + CBC-MAC) AUTOMATION SUITE${NC}"
echo -e "${CYAN}======================================================================\n"

# -----------------------------------------------------------------------------
# 1. Check Tool Availability
# -----------------------------------------------------------------------------
echo -e "${YELLOW}[1/4] Checking EDA & Development Tools Availability...${NC}"
TOOLS=("python3" "iverilog" "vvp" "gtkwave" "verilator")

PYTHON_BIN=""
if command -v python3 &> /dev/null; then
    PYTHON_BIN="python3"
elif command -v python &> /dev/null; then
    PYTHON_BIN="python"
fi

if [ -n "$PYTHON_BIN" ]; then
    echo -e "  [${GREEN}OK${NC}]       python     : FOUND ($($PYTHON_BIN --version))"
else
    echo -e "  [${RED}MISSING${NC}]  python     : NOT FOUND in PATH"
fi

for tool in "iverilog" "vvp" "gtkwave" "verilator"; do
    if command -v "$tool" &> /dev/null; then
        echo -e "  [${GREEN}OK${NC}]       $tool : FOUND ($(command -v "$tool"))"
    else
        echo -e "  [${YELLOW}MISSING${NC}]  $tool : NOT FOUND in PATH"
    fi
done

# -----------------------------------------------------------------------------
# 2. Run Python Golden Model & Generate Test Vectors
# -----------------------------------------------------------------------------
echo -e "\n${YELLOW}[2/4] Running Python Golden Model...${NC}"
if [ -n "$PYTHON_BIN" ]; then
    "$PYTHON_BIN" tb/golden_model.py
else
    echo -e "${RED}[ERROR] Python is required. Aborting.${NC}"
    exit 1
fi

# -----------------------------------------------------------------------------
# 3. Verilator Linting (if available)
# -----------------------------------------------------------------------------
echo -e "\n${YELLOW}[3/4] Running Verilator Linting...${NC}"
if command -v verilator &> /dev/null; then
    echo "  Executing: verilator --lint-only -Wall -Isrc src/*.sv"
    verilator --lint-only -Wall -Isrc \
        src/present80_cipher.sv \
        src/uart_rx.sv \
        src/uart_tx.sv \
        src/secure_uart_top.sv
    echo -e "  >> ${GREEN}Verilator Lint: PASSED (Clean, no warnings/errors)${NC}"
else
    echo -e "  >> ${YELLOW}Verilator not found. Skipping lint step.${NC}"
    echo "     (Install via: sudo apt install verilator / brew install verilator)"
fi

# -----------------------------------------------------------------------------
# 4. Icarus Verilog Compilation & VVP Simulation (if available)
# -----------------------------------------------------------------------------
echo -e "\n${YELLOW}[4/4] Running Icarus Verilog Simulation...${NC}"
if command -v iverilog &> /dev/null && command -v vvp &> /dev/null; then
    echo "  Compiling with iverilog -g2012..."
    iverilog -g2012 -Isrc -o tb/sim.vvp \
        src/present80_cipher.sv \
        src/uart_rx.sv \
        src/uart_tx.sv \
        src/secure_uart_top.sv \
        tb/tb_secure_uart.sv

    echo "  Simulating with vvp..."
    vvp tb/sim.vvp

    echo -e "\n>> ${GREEN}Simulation finished successfully! Waveform generated at tb/wave.vcd${NC}"
    if command -v gtkwave &> /dev/null; then
        echo -e ">> ${CYAN}To view waveforms, run: gtkwave tb/wave.vcd${NC}"
    fi
else
    echo -e "  >> ${YELLOW}iverilog/vvp not found in PATH.${NC}"
    echo "     Install via: sudo apt install iverilog gtkwave (Debian/Ubuntu)"
    echo "                  brew install icarus-verilog gtkwave (macOS)"
fi

echo -e "\n${CYAN}======================================================================${NC}"
echo -e "${CYAN}   AUTOMATION SUITE COMPLETED${NC}"
echo -e "${CYAN}======================================================================\n"
