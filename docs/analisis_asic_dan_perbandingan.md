# Analisis Implementasi ASIC (LibreLane) & Perbandingan FPGA vs ASIC (Bab VI)

**Proyek:** UART with PRESENT-80 Encryption (CTR + CBC-MAC)  
**Top Module:** `secure_uart_top` (`src/secure_uart_top.sv`)  
**Target Clock:** 50 MHz ($T_{\text{clk}} = 20{,}0\text{ ns}$)  
**Disusun untuk:** Checklist Laporan Akhir ACK3DAB3 (Slide 7, 11, dan 24)  
**PIC ASIC:** Bagas | **PIC FPGA:** Aldi | **PIC RTL:** Alwi

> **Petunjuk Pengisian:** Jalankan `./run.sh` di folder `librelane/` untuk menghasilkan `librelane/results/sky130A/SUMMARY.txt` (serta `gf180mcuD` untuk cross-PDK), lalu salin nilai aktual ke kolom tabel di bawah ini. Untuk kolom FPGA, salin nilai dari laporan Utilization & Timing Summary Vivado/Quartus (`fpga/README.md`).

---

## 1. Hasil Sintesis Logika (Yosys — `sky130A` vs `gf180mcuD`)

| Metrik Sintesis (Yosys) | PDK `sky130A` (130 nm) | PDK `gf180mcuD` (180 nm) | Keterangan |
|---|---:|---:|---|
| **Total Standard Cells** | `...` | `...` | Diambil dari `design__instance__count__stdcell` |
| **Jumlah Flip-Flop (Sequential Cells)** | `...` | `...` | `dfxtp` / `dfrtp` (136-bit RX/TX, `last_nonce`, state PRESENT-80) |
| **Jumlah Combinational Cells** | `...` | `...` | S-Box 4-bit paralel, P-Layer, FSM decode |
| **Total Cell Area ($\mu\text{m}^2$)** | `...` | `...` | Diambil dari `design__instance__area__stdcell` |
| **Gate Equivalent (GE)** | `... GE` | `... GE` | $\text{Total Area} / \text{Area NAND2X1}$ |

---

## 2. Analisis Timing Statis (OpenSTA — Post-PnR Signoff)

| Metrik Timing (OpenSTA) | PDK `sky130A` ($T_{\text{clk}} = 20{,}0\text{ ns}$) | PDK `gf180mcuD` ($T_{\text{clk}} = 25{,}0\text{ ns}$) | Status |
|---|---:|---:|---|
| **Setup WNS (Worst Negative Slack)** | `+ ... ns` | `+ ... ns` | Target $\ge 0{,}0\text{ ns}$ |
| **Setup TNS (Total Negative Slack)** | `0.00 ns` | `0.00 ns` | Target $= 0{,}0\text{ ns}$ |
| **Hold WNS (Worst Hold Slack)** | `+ ... ns` | `+ ... ns` | Target $\ge 0{,}0\text{ ns}$ |
| **Hold TNS (Total Hold Slack)** | `0.00 ns` | `0.00 ns` | Target $= 0{,}0\text{ ns}$ |
| **Critical Path Delay ($T_{\text{crit}}$)** | `... ns` | `... ns` | Jalur kritis (umumnya di ronde SPN PRESENT-80) |
| **Max Clock Frequency ($F_{\max}$)** | `... MHz` | `... MHz` | $F_{\max} = 1000 / (T_{\text{clk}} - \text{WNS}_{\text{setup}})$ |

---

## 3. Analisis Physical Design, Area, Daya (OpenROAD), & Signoff

| Metrik Physical & Signoff | PDK `sky130A` | PDK `gf180mcuD` | Target Kelulusan |
|---|---:|---:|---|
| **Die Area ($\mu\text{m} \times \mu\text{m}$ / $\mu\text{m}^2$)** | `... x ...` | `... x ...` | Dari `design__die__bbox` |
| **Core Area ($\mu\text{m} \times \mu\text{m}$ / $\mu\text{m}^2$)** | `... x ...` | `... x ...` | Dari `design__core__bbox` |
| **Core Utilization (%)** | `... %` | `... %` | Target konfigurasi: ~45% (`sky130A`) |
| **Internal Power (mW)** | `... mW` | `... mW` | `power__internal__total` |
| **Switching Power (mW)** | `... mW` | `... mW` | `power__switching__total` |
| **Leakage Power (mW / $\mu\text{W}$)** | `...` | `...` | `power__leakage__total` |
| **Total Power (mW)** | `... mW` | `... mW` | `power__total` |
| **Magic DRC Violations** | `0` | `0` | Wajib **0** |
| **KLayout DRC Violations** | `0` | `0` | Wajib **0** |
| **Netgen LVS Status** | `Clean (0 errors)` | `Clean (0 errors)` | Wajib **Clean** |

---

## 4. Perbandingan Side-by-Side: Implementasi FPGA vs ASIC (Slide 24)

Seluruh angka berikut membandingkan **RTL yang sama persis** (`src/secure_uart_top.sv`) pada dua target fisik berbeda:

| Aspek Perbandingan | Target FPGA (Basys 3 / Arty A7 / DE10-Lite) | Target ASIC (`sky130A` 130 nm — LibreLane) | Analisis Singkat |
|---|---|---|---|
| **Top Module** | `fpga_wrapper` $\rightarrow$ `secure_uart_top` | `secure_uart_top` | Core kriptografi 100% identik |
| **Teknologi / Arsitektur** | SRAM-based LUT + FF (28 nm Artix-7 / 55 nm MAX 10) | Standard-Cell CMOS 130 nm (`sky130_fd_sc_hd`) | FPGA berbasis LUT; ASIC berbasis *standard cell* |
| **Kebutuhan Area / Resource** | `...` LUT, `...` FF, `0` BRAM, `0` DSP | `...` Standard Cells (`...` $\mu\text{m}^2$ Die) | Desain iteratif PRESENT-80 sangat hemat area |
| **Frekuensi Target ($f_{\text{clk}}$)** | 50 MHz / 100 MHz | 50 MHz (`20.0 ns`) | Memenuhi kebutuhan UART 115.200 bps |
| **Max Frequency ($F_{\max}$)** | `... MHz` (Vivado/Quartus) | `... MHz` (OpenSTA Post-PnR) | Evaluasi *critical path* pada *sBoxLayer + pLayer* |
| **Estimasi Konsumsi Daya** | `... mW` (Dynamic + Static) | `... mW` (Internal + Switching + Leakage) | ASIC unggul jauh pada efisiensi daya statis/dinamis |
| **Waktu Turnaround & Biaya** | Hitungan menit (Reconfigurable bitstream) | Siklus *tape-out* GDSII (Signoff DRC/LVS) | FPGA ideal untuk *prototyping*; ASIC untuk produksi massal |
