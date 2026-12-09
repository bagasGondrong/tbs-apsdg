# UART with PRESENT-80 Encryption (CTR + CBC-MAC) — Catatan Metrik ASIC LibreLane (W13)

**Perancangan Sistem UART with PRESENT-80 Encryption Menggunakan Mode CTR dan CBC-MAC**  
**Top Module:** `secure_uart_top` (`src/secure_uart_top.sv`)  
**Target Clock:** 50 MHz ($T_{\text{clk}} = 20{,}0\text{ ns}$)  
**PIC:** Bagas (*ASIC Physical Design & Signoff Lead*)

> **Petunjuk Pengisian (W13):** Jalankan `./run.sh` di direktori `librelane/` untuk mengeksekusi aliran RTL-to-GDSII pada PDK `sky130A` dan `gf180mcuD`. Salin nilai aktual dari `librelane/results/<pdk>/SUMMARY.txt` dan `metrics.json` ke tabel pencatatan metrik W13 di bawah ini.

---

## 1. Metrik Sintesis Logika (Yosys — W13)

| Metrik Sintesis (Yosys) | PDK `sky130A` (130 nm) | PDK `gf180mcuD` (180 nm) | Sumber / Kunci Metrik |
|---|---:|---:|---|
| **Total Standard Cells** | `...` | `...` | `design__instance__count__stdcell` |
| **Jumlah Flip-Flop (Sequential Cells)** | `...` | `...` | `dfxtp` / `dfrtp` (buffer 136-bit, `last_nonce`, state PRESENT-80) |
| **Jumlah Combinational Cells** | `...` | `...` | S-Box 4-bit paralel, P-Layer, FSM decode |
| **Total Cell Area ($\mu\text{m}^2$)** | `...` | `...` | `design__instance__area__stdcell` |
| **Gate Equivalent (GE)** | `... GE` | `... GE` | $\text{Total Cell Area} / \text{Area NAND2X1}$ |

---

## 2. Metrik Timing Statis Post-PnR (OpenSTA — W13)

| Metrik Timing (OpenSTA) | PDK `sky130A` ($T_{\text{clk}} = 20{,}0\text{ ns}$) | PDK `gf180mcuD` ($T_{\text{clk}} = 25{,}0\text{ ns}$) | Target Signoff |
|---|---:|---:|---|
| **Setup WNS (Worst Negative Slack)** | `+ ... ns` | `+ ... ns` | $\ge 0{,}0\text{ ns}$ |
| **Setup TNS (Total Negative Slack)** | `0.00 ns` | `0.00 ns` | $= 0{,}0\text{ ns}$ |
| **Hold WNS (Worst Hold Slack)** | `+ ... ns` | `+ ... ns` | $\ge 0{,}0\text{ ns}$ |
| **Hold TNS (Total Hold Slack)** | `0.00 ns` | `0.00 ns` | $= 0{,}0\text{ ns}$ |
| **Critical Path Delay ($T_{\text{crit}}$)** | `... ns` | `... ns` | Dari laporan `*-openroad-stapostpnr` |
| **Max Clock Frequency ($F_{\max}$)** | `... MHz` | `... MHz` | $F_{\max} = \dfrac{1000}{T_{\text{clk}} - \text{WNS}_{\text{setup}}}$ |

---

## 3. Metrik Floorplan, Daya (OpenROAD), & Signoff Fisik (DRC/LVS — W13)

| Metrik Physical & Signoff | PDK `sky130A` | PDK `gf180mcuD` | Target Signoff |
|---|---:|---:|---|
| **Die Area ($\mu\text{m} \times \mu\text{m}$)** | `... x ...` | `... x ...` | `design__die__bbox` |
| **Core Area ($\mu\text{m} \times \mu\text{m}$)** | `... x ...` | `... x ...` | `design__core__bbox` |
| **Core Utilization (%)** | `... %` | `... %` | `design__instance__utilization` |
| **Internal Power (mW)** | `... mW` | `... mW` | `power__internal__total` |
| **Switching Power (mW)** | `... mW` | `... mW` | `power__switching__total` |
| **Leakage Power (mW / $\mu\text{W}$)** | `...` | `...` | `power__leakage__total` |
| **Total Power (mW)** | `... mW` | `... mW` | `power__total` |
| **Magic DRC Violations** | `0` | `0` | `magic__drc_error__count == 0` |
| **KLayout DRC Violations** | `0` | `0` | `klayout__drc_error__count == 0` |
| **Netgen LVS Status** | `Clean (0 errors)` | `Clean (0 errors)` | `netgen__lvs_error__count == 0` |

---

## 4. Perbandingan Lintas PDK (SkyWater `sky130A` vs GlobalFoundries `gf180mcuD`)

Tabel ringkasan untuk membandingkan hasil eksekusi `./run.sh` pada dua node proses CMOS terbuka dengan **RTL yang sama persis** (`src/secure_uart_top.sv`):

| Parameter Perbandingan Lintas PDK | SkyWater `sky130A` (130 nm) | GlobalFoundries `gf180mcuD` (180 nm) | Selisih / Rasio & Observasi |
|---|---:|---:|---|
| **Target Clock Period ($T_{\text{clk}}$)** | `20.0 ns` (50 MHz) | `25.0 ns` (40 MHz) | `config.json` override per PDK |
| **Target Core Utilization (`FP_CORE_UTIL`)** | `45%` | `40%` | Disesuaikan kepadatan routing metal |
| **Total Standard Cells** | `...` | `...` | Perbandingan jumlah cell hasil Yosys |
| **Total Die Area ($\mu\text{m}^2$)** | `...` | `...` | Skalabilitas geometri 130 nm vs 180 nm |
| **Setup WNS / $F_{\max}$ (MHz)** | `... ns` / `... MHz` | `... ns` / `... MHz` | Kecepatan switching standard cell |
| **Total Power (mW)** | `... mW` | `... mW` | Pengaruh tegangan & kapasitansi gerbang |
| **Signoff (Magic DRC / KLayout DRC / LVS)** | `0 / 0 / Clean` | `0 / 0 / Clean` | Validasi portabilitas lintas PDK |
| **Lokasi Artefak GDSII** | `librelane/results/sky130A/gds/` | `librelane/results/gf180mcuD/gds/` | Dihasilkan otomatis oleh `./run.sh` |
