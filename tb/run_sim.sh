#!/usr/bin/env bash
# =============================================================================
# Script: run_sim.sh
# Description: Automated Verification & Simulation Runner for Linux/Bash/WSL
# Role: Aldi (Verification & FPGA Integration Lead)
# Course: Aplikasi Sistem Digital (ACK3DAB3)
# =============================================================================

set -e

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
NC='\033[0m'

echo -e "\n${CYAN}======================================================================${NC}"
echo -e "${CYAN}   SECURE UART (PRESENT-80 CTR + CBC-MAC) VERIFICATION SUITE${NC}"
echo -e "${CYAN}   Role: Aldi (Verification & FPGA Integration Lead)${NC}"
echo -e "${CYAN}======================================================================\n"

# -----------------------------------------------------------------------------
# 1. Check Tool Availability
# -----------------------------------------------------------------------------
echo -e "${YELLOW}[1/4] Checking EDA & Development Tools Availability...${NC}"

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
echo -e "\n${YELLOW}[2/4] Executing Python Golden Model (ISO/IEC 29192-2 & Protocol)...${NC}"
if [ -n "$PYTHON_BIN" ]; then
    "$PYTHON_BIN" tb/golden_model.py
else
    echo -e "${RED}[ERROR] Python is required. Aborting.${NC}"
    exit 1
fi

# -----------------------------------------------------------------------------
# 3. Check RTL Source Files in src/
# -----------------------------------------------------------------------------
echo -e "\n${YELLOW}[3/4] Checking RTL Source Files in 'src/'...${NC}"
SRC_FILES=(src/*.sv)

if [ ! -e "${SRC_FILES[0]}" ]; then
    echo -e "  ${MAGENTA}----------------------------------------------------------------------${NC}"
    echo -e "  ${MAGENTA}[INFO] Folder 'src/' is currently empty (waiting for RTL from Alwi).${NC}"
    echo -e "  ${MAGENTA}[INFO] Verification suite (Golden Model & Testbench) is 100% READY.${NC}"
    echo -e "  ${MAGENTA}[INFO] Simulation will automatically run as soon as 'src/*.sv' is added.${NC}"
    echo -e "  ${MAGENTA}----------------------------------------------------------------------${NC}"
    echo -e "\n>> ${GREEN}Verification environment setup completed successfully.${NC}\n"
    exit 0
else
    echo -e "  ${GREEN}Found SystemVerilog file(s) in 'src/':${NC}"
    for f in "${SRC_FILES[@]}"; do
        echo "    - $(basename "$f")"
    done
fi

# -----------------------------------------------------------------------------
# 4. RTL Linting and Simulation (when src/*.sv is available)
# -----------------------------------------------------------------------------
echo -e "\n${YELLOW}[4/4] Running Linting and Simulation...${NC}"

if command -v verilator &> /dev/null; then
    echo "  [Verilator] Running lint check: verilator --lint-only -Wall -Isrc src/*.sv"
    verilator --lint-only -Wall -Isrc src/*.sv
    echo -e "  >> ${GREEN}Verilator Lint: PASSED (Clean, no warnings/errors)${NC}"
else
    echo -e "  >> ${YELLOW}Verilator not found. Skipping lint step.${NC}"
fi

if command -v iverilog &> /dev/null && command -v vvp &> /dev/null; then
    echo "  [Icarus Verilog] Compiling with iverilog -g2012..."
    iverilog -g2012 -Isrc -o tb/sim.vvp src/*.sv tb/tb_secure_uart.sv

    echo "  [VVP] Simulating tb/sim.vvp..."
    vvp tb/sim.vvp

    echo -e "\n>> ${GREEN}Simulation finished successfully! Waveform generated at tb/wave.vcd${NC}"
    if command -v gtkwave &> /dev/null; then
        echo -e ">> ${CYAN}To view waveforms, run: gtkwave tb/wave.vcd tb/view.gtkw${NC}"
    fi
else
    echo -e "  >> ${YELLOW}iverilog/vvp not found in PATH. Skipping simulation.${NC}"
fi

echo -e "\n${CYAN}======================================================================${NC}"
echo -e "${CYAN}   AUTOMATION SUITE COMPLETED${NC}"
echo -e "${CYAN}======================================================================\n"
