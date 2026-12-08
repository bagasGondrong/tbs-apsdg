#!/usr/bin/env bash
set -e
#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

echo "=== [0/2] Validasi Golden Model & Vektor Uji TB ==="
if command -v python3 &> /dev/null; then
    python3 "${REPO_ROOT}/tb/gen_vectors.py"
elif command -v python &> /dev/null; then
    python "${REPO_ROOT}/tb/gen_vectors.py"
fi

cd "${SCRIPT_DIR}"

echo "=== [1/2] Menjalankan LibreLane pada PDK sky130A ==="
librelane config.json \
    --pdk sky130A \
    --run-tag run_sky130 \
    --overwrite

echo "=== [2/2] Menjalankan LibreLane pada PDK gf180mcuD (Cross-PDK) ==="
librelane config.json \
    --pdk gf180mcuD \
    --run-tag run_gf180mcu \
    --overwrite

echo "=== Selesai! Output GDS tersedia di librelane/runs/run_sky130/final/gds/ ==="
echo "=== [1/2] Menjalankan LibreLane pada PDK sky130A ==="
librelane config.json \
    --pdk sky130A \
    --run-tag run_sky130 \
    --overwrite

echo "=== [2/2] Menjalankan LibreLane pada PDK gf180mcuD (Extra Credit Cross-PDK) ==="
librelane config.json \
    --pdk gf180mcuD \
    --run-tag run_gf180mcu \
    --overwrite

echo "=== Selesai! Cek hasil GDS & laporan DRC/LVS di folder runs/ ==="
