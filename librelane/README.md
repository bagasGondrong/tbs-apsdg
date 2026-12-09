# UART with PRESENT-80 Encryption (CTR + CBC-MAC) — Aliran ASIC LibreLane (W13)

**Perancangan Sistem UART with PRESENT-80 Encryption Menggunakan Mode CTR dan CBC-MAC**  
**Top Module:** `secure_uart_top` (`src/secure_uart_top.sv`)  
**Clock Target:** 50 MHz (`CLOCK_PERIOD = 20.0 ns`)  
**PIC:** Bagas (*ASIC Physical Design & Signoff Lead*)

---

## 1. Kelengkapan Konfigurasi (Zero-Config-Edit Run)

Seluruh berkas di direktori `librelane/` telah disinkronkan 100% dengan `src/secure_uart_top.sv`:

- **[`config.json`](config.json)**:
  - `DESIGN_NAME`: `"secure_uart_top"`
  - `VERILOG_FILES`: `../src/secure_uart_top.sv`, `../src/present80_engine.sv`, `../src/uart_rx.sv`, `../src/uart_tx.sv`
  - `CLOCK_PORT`: `"clk"` dengan `CLOCK_PERIOD: 20.0` (50 MHz)
  - `FP_PIN_ORDER_CFG`: `dir::pin_order.cfg`
  - Mendukung multi-PDK: **`sky130A`** (utama, `20.0 ns`) dan **`gf180mcuD`** (cross-PDK, `25.0 ns`).
  - Mengaktifkan signoff penuh: `RUN_KLAYOUT_XOR`, `RUN_KLAYOUT_DRC`, `RUN_MAGIC_DRC`, dan `RUN_LVS`.
- **[`pin_order.cfg`](pin_order.cfg)**:
  Memetakan seluruh 9 port top-level `secure_uart_top` tanpa nama pin usang:
  - `#N`: `clk`, `rst_n`
  - `#W`: `uart_rx_i`
  - `#E`: `uart_tx_o`, `busy_o`
  - `#S`: `led_ack`, `led_err_auth`, `led_err_replay`, `led_err_hdr`
- **[`run.sh`](run.sh)**:
  Menjalankan validasi vektor uji, mengeksekusi LibreLane (mendukung CLI native/Nix maupun fallback Docker), dan otomatis mengumpulkan `.gds`, `metrics.json`, serta laporan Yosys/OpenSTA/OpenROAD/DRC/LVS ke folder `librelane/results/<pdk>/`.

---

## 2. Cara Menjalankan Aliran RTL-to-GDSII

### Opsi A: Menggunakan LibreLane CLI / Nix Shell (Linux / WSL2)
```bash
cd librelane
chmod +x run.sh
./run.sh
```
Jika hanya ingin menjalankan `sky130A` terlebih dahulu:
```bash
SKIP_GF180=1 ./run.sh
```

### Opsi B: Menggunakan Docker (Tanpa Instalasi Nix Lokal)
Pastikan Docker Desktop / Docker Engine berjalan, lalu jalankan dari root repositori atau folder `librelane/`:
```bash
cd librelane
chmod +x run.sh
./run.sh
```
Atau jalankan container LibreLane secara eksplisit:
```bash
docker run --rm -v "$(pwd):/work" -w /work/librelane \
  ghcr.io/librelane/librelane:latest \
  librelane config.json --pdk sky130A --run-tag run_sky130 --overwrite
```

---

## 3. Cara Membaca Log & Signoff Metrics untuk Bab VI

Setelah `./run.sh` selesai, ringkasan otomatis tersedia di `librelane/results/sky130A/SUMMARY.txt` dan `metrics.json`. Detail log tiap tahap berada di `librelane/runs/run_sky130/`:

1. **Yosys Synthesis (`06-yosys-synthesis/` atau `results/sky130A/reports/`):**
   - Cari bagian `Printing statistics` / `Number of cells`, `Chip area for module '\secure_uart_top'`, serta jumlah flip-flop (`sky130_fd_sc_hd__dfxtp` / `dfrtp`).
2. **OpenSTA Static Timing Analysis (`final/metrics.json` & `*-openroad-stapostpnr/`):**
   - Cek `timing__setup__ws` (WNS Setup, harus $\ge 0\text{ ns}$), `timing__setup__tns`, `timing__hold__ws` (WNS Hold, harus $\ge 0\text{ ns}$), dan `timing__hold__tns`.
   - Hitung $F_{\max}$:
     $$F_{\max} = \frac{1000}{T_{\text{clk}} - \text{WNS}_{\text{setup}}} \text{ MHz}$$
3. **OpenROAD Floorplan, Utilization & Power:**
   - Cek `design__die__bbox`, `design__core__bbox`, `design__instance__utilization`, serta `power__internal__total`, `power__switching__total`, `power__leakage__total`, dan `power__total`.
4. **Physical Verification Signoff (DRC & LVS):**
   - Pastikan `magic__drc_error__count == 0`, `klayout__drc_error__count == 0`, dan `netgen__lvs_error__count == 0`.

---

## 4. Membuka Layout `.gds` di KLayout

Untuk inspeksi visual standard-cell placement, clock tree, power grid, dan routing metal:
```bash
klayout librelane/results/sky130A/gds/secure_uart_top.gds
```
*(Gunakan file layer properties `.lyp` milik PDK `sky130A` jika ingin menampilkan warna layer metal `met1`–`met5` secara akurat, lalu ambil screenshot untuk lampiran Bab VI laporan akhir.)*
