#!/usr/bin/env bash
# =============================================================================
# Script: librelane/run.sh
# Description: LibreLane RTL-to-GDSII Flow Runner & Signoff Report Collector
# Target RTL : src/secure_uart_top.sv (50 MHz -> 20.0 ns)
# Role       : Bagas (ASIC Physical Design & Signoff Lead - W13)
# Course     : Aplikasi Sistem Digital (ACK3DAB3)
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
RESULTS_ROOT="${SCRIPT_DIR}/results"

echo "======================================================================"
echo "  LIBRELANE RTL-TO-GDSII FLOW - secure_uart_top (50 MHz / 20.0 ns)"
echo "======================================================================"

# -----------------------------------------------------------------------------
# 0. Pre-flight: Validate Test Vectors & JSON Config
# -----------------------------------------------------------------------------
echo "[0/3] Pre-flight check: Golden Model & config.json..."
PYTHON_BIN=""
if command -v python3 &> /dev/null; then
    PYTHON_BIN="python3"
elif command -v python &> /dev/null; then
    PYTHON_BIN="python"
fi

if [ -n "${PYTHON_BIN}" ]; then
    "${PYTHON_BIN}" "${REPO_ROOT}/tb/gen_vectors.py"
    "${PYTHON_BIN}" -c "import json; json.load(open('${SCRIPT_DIR}/config.json'))"
    echo "  -> JSON config.json syntax: VALID"
fi

# -----------------------------------------------------------------------------
# Helper: Execute LibreLane via native CLI (Nix/venv) or Docker fallback
# -----------------------------------------------------------------------------
run_librelane() {
    local pdk="$1"
    local run_tag="$2"

    if command -v librelane &> /dev/null; then
        (cd "${SCRIPT_DIR}" && librelane config.json --pdk "${pdk}" --run-tag "${run_tag}" --overwrite)
    elif command -v docker &> /dev/null; then
        local img="${LIBRELANE_IMAGE:-ghcr.io/librelane/librelane:latest}"
        echo "  -> 'librelane' CLI not in PATH; using Docker image: ${img}"
        docker run --rm \
            -v "${REPO_ROOT}:/work" \
            -w /work/librelane \
            "${img}" \
            librelane config.json --pdk "${pdk}" --run-tag "${run_tag}" --overwrite
    else
        echo "[ERROR] Neither 'librelane' nor 'docker' is installed/available in PATH."
        echo "        Please install LibreLane via Nix or Docker. See librelane/README.md."
        exit 1
    fi
}

# -----------------------------------------------------------------------------
# Helper: Collect key metrics, GDS, and signoff logs into librelane/results/
# -----------------------------------------------------------------------------
collect_results() {
    local pdk="$1"
    local run_tag="$2"
    local run_dir="${SCRIPT_DIR}/runs/${run_tag}"
    local out_dir="${RESULTS_ROOT}/${pdk}"

    if [ ! -d "${run_dir}" ]; then
        echo "[WARN] Run directory not found: ${run_dir}"
        return 0
    fi

    mkdir -p "${out_dir}/reports" "${out_dir}/gds"
    echo "  -> Collecting final GDS & signoff reports into ${out_dir}..."

    # Copy final GDSII
    find "${run_dir}/final/gds" -maxdepth 1 -type f -name "*.gds*" -exec cp -f {} "${out_dir}/gds/" \; 2>/dev/null || true

    # Copy key summary files if present
    [ -f "${run_dir}/final/metrics.json" ] && cp -f "${run_dir}/final/metrics.json" "${out_dir}/" || true
    [ -f "${run_dir}/final/metrics.csv" ]  && cp -f "${run_dir}/final/metrics.csv"  "${out_dir}/" || true

    # Copy Yosys synthesis stats, OpenSTA timing, OpenROAD power/area, Magic/KLayout DRC & LVS
    find "${run_dir}" -type f \( \
        -name "*stat*.rpt" -o -name "*stat*.txt" -o \
        -name "*sta*.rpt"  -o -name "*tns*" -o -name "*wns*" -o \
        -name "*power*.rpt" -o -name "*drc*.rpt" -o -name "*lvs*.rpt" \
    \) -exec cp -f {} "${out_dir}/reports/" \; 2>/dev/null || true

    # Generate concise human-readable summary for Bab VI
    local summary="${out_dir}/SUMMARY.txt"
    {
        echo "======================================================================"
        echo "LibreLane Signoff Summary - secure_uart_top (${pdk})"
        echo "Run Tag : ${run_tag}"
        echo "Date    : $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
        echo "======================================================================"
        if [ -f "${out_dir}/metrics.json" ] && [ -n "${PYTHON_BIN}" ]; then
            "${PYTHON_BIN}" - <<PY
import json
m = json.load(open("${out_dir}/metrics.json"))
keys = [
    "design__instance__count__stdcell",
    "design__instance__area__stdcell",
    "design__die__bbox",
    "design__core__bbox",
    "design__instance__utilization",
    "timing__setup__ws",
    "timing__setup__tns",
    "timing__hold__ws",
    "timing__hold__tns",
    "power__total",
    "power__internal__total",
    "power__switching__total",
    "power__leakage__total",
    "magic__drc_error__count",
    "klayout__drc_error__count",
    "netgen__lvs_error__count",
]
for k in keys:
    if k in m:
        print(f"{k:<42} : {m[k]}")
PY
        else
            echo "metrics.json not found; check ${out_dir}/reports/ for raw logs."
        fi
    } > "${summary}"
    cat "${summary}"
}

# -----------------------------------------------------------------------------
# 1. Run Primary PDK: sky130A (20.0 ns = 50 MHz)
# -----------------------------------------------------------------------------
echo ""
echo "=== [1/3] Menjalankan LibreLane pada PDK sky130A (CLOCK_PERIOD = 20.0 ns) ==="
run_librelane "sky130A" "run_sky130"
collect_results "sky130A" "run_sky130"

# -----------------------------------------------------------------------------
# 2. Run Cross-PDK (Optional / Extra Credit): gf180mcuD
# -----------------------------------------------------------------------------
echo ""
echo "=== [2/3] Menjalankan LibreLane pada PDK gf180mcuD (Cross-PDK) ==="
if [ "${SKIP_GF180:-0}" = "1" ]; then
    echo "  -> SKIP_GF180=1 set, skipping gf180mcuD."
else
    run_librelane "gf180mcuD" "run_gf180mcu"
    collect_results "gf180mcuD" "run_gf180mcu"
fi

echo ""
echo "=== [3/3] SELESAI! ==="
echo "  - GDSII & Ringkasan Signoff : librelane/results/"
echo "  - Raw LibreLane Runs        : librelane/runs/"
