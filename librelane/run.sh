#!/usr/bin/env bash
set -e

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
