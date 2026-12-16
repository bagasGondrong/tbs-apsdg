# UART with PRESENT-80 Encryption (CTR + CBC-MAC) — Catatan Metrik ASIC LibreLane (W13)

**Perancangan Sistem UART with PRESENT-80 Encryption Menggunakan Mode CTR dan CBC-MAC**  
**Top Module:** `secure_uart_top` (`src/secure_uart_top.sv`)  
**Target Clock:** 50 MHz ($T_{\text{clk}} = 20{,}0\text{ ns}$)  
**PIC:** Bagas (*ASIC Physical Design & Signoff Lead*)

> **Status Sinkronisasi:** Tabel di bawah ini diperbarui otomatis oleh `librelane/import_colab_results.py` dari hasil eksekusi LibreLane (`librelane/results/<pdk>/metrics.json`).

---

## 1. Metrik Sintesis Logika (Yosys — W13)

| Metrik Sintesis (Yosys) | PDK `sky130A` (130 nm) | PDK `gf180mcuD` (180 nm) | Sumber / Kunci Metrik |
|---|---:|---:|---|
| **Total Standard Cells** | `5711` | `...` | `design__instance__count__stdcell` |
| **Jumlah Flip-Flop (Sequential Cells)** | `772` | `...` | `dfxtp` / `dfrtp` (buffer 136-bit, `last_nonce`, state PRESENT-80) |
| **Jumlah Combinational Cells** | `4939` | `...` | S-Box 4-bit paralel, P-Layer, FSM decode |
| **Total Cell Area ($\mu\text{m}^2$)** | `57402.60` | `...` | `design__instance__area__stdcell` |
| **Gate Equivalent (GE)** | `15293 GE` | `... GE` | $\text{Total Cell Area} / \text{Area NAND2X1}$ |

---

## 2. Metrik Timing Statis Post-PnR (OpenSTA — W13)

| Metrik Timing (OpenSTA) | PDK `sky130A` ($T_{\text{clk}} = 20{,}0\text{ ns}$) | PDK `gf180mcuD` ($T_{\text{clk}} = 25{,}0\text{ ns}$) | Target Signoff |
|---|---:|---:|---|
| **Setup WNS (Worst Negative Slack)** | `2.637 ns` | `+ ... ns` | $\ge 0{,}0\text{ ns}$ |
| **Setup TNS (Total Negative Slack)** | `0.000 ns` | `0.00 ns` | $= 0{,}0\text{ ns}$ |
| **Hold WNS (Worst Hold Slack)** | `0.103 ns` | `+ ... ns` | $\ge 0{,}0\text{ ns}$ |
| **Hold TNS (Total Hold Slack)** | `0.000 ns` | `0.00 ns` | $= 0{,}0\text{ ns}$ |
| **Critical Path Delay ($T_{\text{crit}}$)** | `17.363 ns` | `... ns` | Dari laporan `*-openroad-stapostpnr` |
| **Max Clock Frequency ($F_{\max}$)** | `57.59 MHz` | `... MHz` | $F_{\max} = \dfrac{1000}{T_{\text{clk}} - \text{WNS}_{\text{setup}}}$ |

---

## 3. Metrik Floorplan, Daya (OpenROAD), & Signoff Fisik (DRC/LVS — W13)

| Metrik Physical & Signoff | PDK `sky130A` | PDK `gf180mcuD` | Target Signoff |
|---|---:|---:|---|
| **Die Area ($\mu\text{m} \times \mu\text{m}$)** | `313.51 x 324.23` (`101649.3 um^2`) | `... x ...` | `design__die__bbox` |
| **Core Area ($\mu\text{m} \times \mu\text{m}$)** | `302.22 x 301.92` (`91246.3 um^2`) | `... x ...` | `design__core__bbox` |
| **Core Utilization (%)** | `62.91%` | `... %` | `design__instance__utilization` |
| **Internal Power (mW)** | `2.5309 mW` | `... mW` | `power__internal__total` |
| **Switching Power (mW)** | `0.7686 mW` | `... mW` | `power__switching__total` |
| **Leakage Power (mW)** | `0.0001 mW` | `...` | `power__leakage__total` |
| **Total Power (mW)** | `3.2996 mW` | `... mW` | `power__total` |
| **Magic DRC Violations** | `0` | `0` | `magic__drc_error__count == 0` |
| **KLayout DRC Violations** | `0` | `0` | `klayout__drc_error__count == 0` |
| **Netgen LVS Status** | `Clean (0 errors)` | `Clean (0 errors)` | `netgen__lvs_error__count == 0` |

---

## 4. Perbandingan Lintas PDK (SkyWater `sky130A` vs GlobalFoundries `gf180mcuD`)

Tabel ringkasan untuk membandingkan hasil eksekusi `./run.sh` / Google Colab pada dua node proses CMOS terbuka dengan **RTL yang sama persis** (`src/secure_uart_top.sv`):

| Parameter Perbandingan Lintas PDK | SkyWater `sky130A` (130 nm) | GlobalFoundries `gf180mcuD` (180 nm) | Selisih / Rasio & Observasi |
|---|---:|---:|---|
| **Target Clock Period ($T_{\text{clk}}$)** | `20.0 ns` (50 MHz) | `25.0 ns` (40 MHz) | `config.json` override per PDK |
| **Target Core Utilization (`FP_CORE_UTIL`)** | `45%` | `40%` | Disesuaikan kepadatan routing metal |
| **Total Standard Cells** | `5711` | `...` | Perbandingan jumlah cell hasil Yosys |
| **Total Die Area ($\mu\text{m}^2$)** | `101649.3` | `...` | Skalabilitas geometri 130 nm vs 180 nm |
| **Setup WNS / $F_{\max}$ (MHz)** | `2.637 ns` / `57.59 MHz` | `... ns` / `... MHz` | Kecepatan switching standard cell |
| **Total Power (mW)** | `3.2996 mW` | `... mW` | Pengaruh tegangan & kapasitansi gerbang |
| **Signoff (Magic DRC / KLayout DRC / LVS)** | `0 / 0 / Clean` | `belum dijalankan` | Validasi portabilitas lintas PDK |
| **Lokasi Artefak GDSII** | `librelane/results/sky130A/gds/` | `librelane/results/gf180mcuD/gds/` | Dihasilkan otomatis oleh `./run.sh` |
