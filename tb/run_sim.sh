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
echo -e "${CYAN}======================================================================${NC}\n"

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
# 2. Run Python Golden Model & Vector Generator
# -----------------------------------------------------------------------------
echo -e "\n${YELLOW}[2/4] Generating & Validating Test Vectors (ISO/IEC 29192-2 & 17B Protocol)...${NC}"
if [ -n "$PYTHON_BIN" ]; then
    "$PYTHON_BIN" tb/golden_model.py
    "$PYTHON_BIN" tb/gen_vectors.py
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
# 4. RTL Linting and Simulation
# -----------------------------------------------------------------------------
echo -e "\n${YELLOW}[4/4] Running Linting and Simulation...${NC}"

if command -v verilator &> /dev/null; then
    echo "  [Verilator] Running lint check on src/*.sv (top: secure_uart_top)..."
    verilator --lint-only -Wall -Wno-DECLFILENAME --top-module secure_uart_top -Isrc src/*.sv
    echo -e "  >> ${GREEN}Verilator Lint (src): PASSED (0 warnings, 0 errors)${NC}"

    if [ -f "fpga/fpga_wrapper.sv" ]; then
        echo "  [Verilator] Running lint check on fpga/fpga_wrapper.sv..."
        verilator --lint-only -Wall -Wno-DECLFILENAME --top-module fpga_wrapper -Isrc src/*.sv fpga/fpga_wrapper.sv
        echo -e "  >> ${GREEN}Verilator Lint (fpga_wrapper): PASSED (0 warnings, 0 errors)${NC}"
    fi
else
    echo -e "  >> ${YELLOW}Verilator not found. Skipping lint step.${NC}"
fi

if command -v iverilog &> /dev/null && command -v vvp &> /dev/null; then
    echo "  [Icarus Verilog] Compiling RTL + tb/tb_secure_uart.sv (-g2012)..."
    if ! iverilog -g2012 -Isrc -o tb/sim.vvp src/*.sv tb/tb_secure_uart.sv 2>/dev/null; then
        mkdir -p obj_dir/ivl_src
        for f in src/*.sv; do
            sed -E 's/([a-zA-Z0-9_]+)[[:space:]]*<=[[:space:]]*([a-zA-Z0-9_]+)[[:space:]]*\?[[:space:]]*([a-zA-Z0-9_]+)[[:space:]]*:[[:space:]]*([a-zA-Z0-9_]+)[[:space:]]*;/if (\2) \1 <= \3; else \1 <= \4;/g' "$f" > "obj_dir/ivl_src/$(basename "$f")"
        done
        iverilog -g2012 -Iobj_dir/ivl_src -o tb/sim.vvp obj_dir/ivl_src/*.sv tb/tb_secure_uart.sv
        rm -rf obj_dir
    fi

    echo "  [VVP] Simulating tb/sim.vvp..."
    SIM_OUT=$(vvp tb/sim.vvp)
    echo "$SIM_OUT"

    if ! echo "$SIM_OUT" | grep -q "ALL 4 TEST SCENARIOS PASSED SUCCESSFULLY"; then
        echo -e "\n${RED}[ERROR] Simulation failed!${NC}"
        exit 1
    fi

    echo -e "\n>> ${GREEN}Simulation PASSED 100%! Waveform generated at tb/wave.vcd${NC}"
    if command -v gtkwave &> /dev/null; then
        echo -e ">> ${CYAN}To view waveforms, run: gtkwave tb/wave.vcd tb/view.gtkw${NC}"
    fi
elif command -v verilator &> /dev/null && command -v make &> /dev/null; then
    echo "  [Verilator] Compiling & running binary simulation..."
    verilator --binary --timing --trace -Wno-fatal -Wno-lint --top-module tb_secure_uart -Mdir obj_dir src/*.sv tb/tb_secure_uart.sv
    ./obj_dir/Vtb_secure_uart
    rm -rf obj_dir
else
    echo -e "  >> ${YELLOW}iverilog/vvp not found in PATH. Skipping simulation.${NC}"
fi

echo -e "\n${CYAN}======================================================================${NC}"
echo -e "${CYAN}   AUTOMATION SUITE COMPLETED${NC}"
echo -e "${CYAN}======================================================================${NC}\n"
