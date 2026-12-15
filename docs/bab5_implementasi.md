# BAB V — IMPLEMENTASI

**Proyek:** UART with PRESENT-80 Encryption (CTR + CBC-MAC)  
**Judul Laporan:** Perancangan Sistem UART with PRESENT-80 Encryption Menggunakan Mode CTR dan CBC-MAC  
**PIC Penulisan:** Aldi (*Anggota 2 — Verification & FPGA Integration Lead*)  
**Standar Format Lampiran Word:** Times New Roman 12 pt, spasi 1,5, margin 4-3-3-3 cm, kode sumber HDL Courier New 10 pt.

---

## 5.1 Struktur Repositori dan Pembagian Peran Tim

Seluruh artefak pengembangan perangkat lunak, RTL, verifikasi, implementasi FPGA, dan aliran ASIC dikelola dalam satu repositori Git terpusat (`https://github.com/bagasGondrong/tbs-apsdg`) dengan batasan direktori (*workspace boundaries*) yang jelas agar ketiga anggota tim dapat bekerja secara paralel tanpa konflik versi (Tabel 5.1).

**Tabel 5.1 — Pembagian Peran, Direktori Kerja, dan Tanggung Jawab Tim**

| Anggota | Peran Utama | Direktori Git | Tanggung Jawab Teknis & Laporan |
|---|---|---|---|
| **Alwi** (Anggota 1) | RTL & Architecture Lead | `src/`, `docs/` (diagram) | Perancangan RTL portabel (`secure_uart_top.sv`, `present80_engine.sv`, `uart_rx.sv`, `uart_tx.sv`), diagram blok, datapath–control, FSM, tabel antarmuka, serta penulisan Bab III & Bab IV. |
| **Aldi** (Anggota 2) | Verification & FPGA Integration Lead | `tb/`, `fpga/`, `README.md`, `.gitignore` | *Golden model* Python (`golden_model.py`), vektor uji (`test_vectors.hex`), *self-checking testbench* 7 skenario (`tb_secure_uart.sv`), *wrapper* FPGA & *constraints* multi-board, skrip uji UART real-time (`host_uart_test.py`), serta penulisan Bab II, Bab V, & AI-Use Statement. |
| **Bagas** (Anggota 3) | ASIC Physical Design & Signoff Lead | `librelane/`, `docs/analisis_asic_dan_perbandingan.md` | Konfigurasi aliran RTL-to-GDSII LibreLane (`config.json`, `pin_order.cfg`, `run.sh`, `run_librelane_colab.ipynb`), signoff DRC/LVS, analisis log Yosys/OpenSTA/OpenROAD, serta penulisan Bab I, Bab VI, & Bab VII. |

---

## 5.2 Implementasi RTL Inti Portabel (`src/`)

Inti sistem (`src/`) terdiri atas empat berkas SystemVerilog yang sepenuhnya portabel, bebas *latch*, memakai `always_ff` dan `always_comb`, serta tidak memuat primitif vendor FPGA maupun ASIC:

1. **`src/present80_engine.sv`:** Mesin enkripsi blok PRESENT-80 iteratif (1 ronde per siklus clock) dengan FSM internal 3 state (`E_IDLE`, `E_ROUND`, `E_FINAL`). Total latensi dari pulsa `start` hingga `done` adalah 33 siklus clock (31 ronde SPN ditambah 1 siklus XOR kunci akhir $K_{32}$).
2. **`src/uart_rx.sv`:** Penerima serial UART 8N1 (*LSB-first*) berparameter `CLKS_PER_BIT` dengan *2-FF synchronizer* pada `rx_i` dan pencuplikan titik tengah (*mid-bit sampling*). Menghasilkan pulsa 1 siklus `valid_o` ketika bit stop berlogika `1`.
3. **`src/uart_tx.sv`:** Pengirim serial UART 8N1 berparameter `CLKS_PER_BIT` yang menggeser 8 bit data dari LSB ke MSB dan mengaktifkan indikator `busy_o` selama transmisi berlangsung.
4. **`src/secure_uart_top.sv`:** Modul top-level berparameter `CLK_HZ = 50_000_000`, `BAUD = 115_200`, dan `KEY = 80'h0123_4567_89AB_CDEF_0123`. Modul ini menerapkan FSM 7 state berbasis `enum` (`S_RX`, `S_DECODE`, `S_KS`, `S_MAC1`, `S_MAC2`, `S_CHECK`, `S_TX`) yang berbagi pakai satu unit `present80_engine` secara bergantian untuk membangkitkan *keystream* CTR dan menghitung dua blok CBC-MAC. Selain itu terdapat pencacah `idle_cnt` (*inter-byte timeout* sebesar `20 * CLKS_PER_BIT`) pada state `S_RX` untuk membuang bingkai parsial yang macet serta register 32-bit `last_nonce` untuk proteksi *replay* pada bingkai dekripsi `0xA2`.

---

## 5.3 Implementasi Lingkungan Verifikasi Otomatis (`tb/`)

Verifikasi fungsional dilakukan menggunakan arsitektur uji otomatis berbasis *golden model* sehingga setiap perubahan RTL dapat diuji secara menyeluruh dalam satu perintah.

### 5.3.1 Golden Model Python (`tb/golden_model.py` & `tb/gen_vectors.py`)
Skrip `tb/golden_model.py` mengimplementasikan cipher PRESENT-80 sesuai spesifikasi ISO/IEC 29192-2 dan terlebih dahulu menjalankan *self-check* otomatis terhadap 4 vektor uji resmi ISO/IEC 29192-2 Appendix I:

- `PT = 0x0000000000000000`, `Key = 0x00000000000000000000` $\rightarrow$ `CT = 0x5579C1387B228445` (`[PASS]`)
- `PT = 0xFFFFFFFFFFFFFFFF`, `Key = 0x00000000000000000000` $\rightarrow$ `CT = 0xA112FFC72F68417B` (`[PASS]`)
- `PT = 0x0000000000000000`, `Key = 0xFFFFFFFFFFFFFFFFFFFF` $\rightarrow$ `CT = 0xE72C46C0F5945049` (`[PASS]`)
- `PT = 0xFFFFFFFFFFFFFFFF`, `Key = 0xFFFFFFFFFFFFFFFFFFFF` $\rightarrow$ `CT = 0x3333DCD3213210D2` (`[PASS]`)

Selanjutnya model protokol `SecureUARTDeviceModel` membangkitkan 136 byte vektor uji (4 skenario kripto $\times$ 34 byte = 17 byte masukan + 17 byte keluaran) ke berkas `tb/test_vectors.hex` untuk dibaca oleh SystemVerilog `$readmemh`.

### 5.3.2 Self-Checking Testbench (`tb/tb_secure_uart.sv`)
Testbench `tb_secure_uart` meng-instantiate `secure_uart_top` pada clock 50 MHz (`CLK_PERIOD = 20.0 ns`) dan baud rate 115.200 bps (`CLKS_PER_BIT = 434`), menggunakan tugas *bit-banging* UART 8N1 (`uart_send_byte` dan `uart_recv_byte`), menyimpan gelombang ke `tb/wave.vcd` (`$dumpfile`/`$dumpvars`), serta memverifikasi **7 skenario uji** untuk memastikan cakupan 100% seluruh state dan transisi FSM (Tabel 5.2).

**Tabel 5.2 — Daftar Skenario Uji dan Cakupan Transisi FSM pada `tb_secure_uart.sv`**

| No | Skenario Uji | Masukan / Aksi | Keluaran & Status LED Diharapkan | Cakupan State / Cabang FSM |
|---|---|---|---|---|
| 1 | Normal Encrypt + Generate MAC | `0xA1`, Nonce=1, PT=`0x0123456789ABCDEF` | Header `0xA2`, CT=`0x6C8258909AE3F3B6`, Tag=`0x35AAB81C`; semua LED `0` | `S_RX` $\rightarrow$ `S_DECODE` $\rightarrow$ `S_KS` $\rightarrow$ `S_MAC1` $\rightarrow$ `S_MAC2` $\rightarrow$ `S_CHECK` $\rightarrow$ `S_TX` |
| 2 | Normal Decrypt + Verify MAC | `0xA2`, Nonce=2, CT & Tag valid | Header `0xC1` (ACK), PT=`0x0123456789ABCDEF`; `led_ack = 1` | `S_DECODE` $\rightarrow$ `S_MAC1` $\rightarrow$ `S_MAC2` $\rightarrow$ `S_CHECK` $\rightarrow$ `S_KS` $\rightarrow$ `S_TX` |
| 3 | Tampering Attack (1-bit flip) | `0xA2`, Nonce=3, bit LSB CT diubah | Header `0xE1` (`ERR_AUTH`), 16 byte nol; `led_err_auth = 1` | Cabang gagal MAC di `S_CHECK` |
| 4 | Replay Attack (stale nonce) | `0xA2`, Nonce=1 diulang saat `last_nonce=2` | Header `0xE2` (`ERR_REPLAY`), 16 byte nol; `led_err_replay = 1` | Cabang gagal *replay* di `S_CHECK` |
| 5 | Unknown Header | Header `0xFF` + 16 byte nol | Header `0xE3` (`ERR_HDR`), 16 byte nol; `led_err_hdr = 1` | Cabang `default` di `S_DECODE` |
| 6 | Inter-Byte Timeout Recovery | 3 byte parsial lalu jeda $> 20 \times \text{CLKS\_PER\_BIT}$ | `busy_o = 0`, frame `0xA1` berikutnya berhasil (`0xA2`) | Cabang `idle_cnt == TIMEOUT_CLKS` di `S_RX` |
| 7 | Active-Low Reset (`rst_n`) | Pulsa `rst_n = 0` lalu kirim ulang Nonce=1 | Seluruh LED & `last_nonce` ter-reset, Nonce=1 diterima (`0xC1`) | Jalur reset asinkron semua register |

### 5.3.3 Otomasi Linting & Simulasi (`tb/run_sim.ps1` & `tb/run_sim.sh`)
Skrip otomasi `tb/run_sim.ps1` (Windows PowerShell) dan `tb/run_sim.sh` (Linux/WSL) mengeksekusi empat tahap secara berurutan:
1. Pemeriksaan ketersediaan perkakas (`python`, `verilator`, `iverilog`, `vvp`, `gtkwave`).
2. Eksekusi `tb/golden_model.py` dan `tb/gen_vectors.py` untuk pembaruan `tb/test_vectors.hex`.
3. Linting ketat `verilator --lint-only -Wall` pada `src/*.sv` (`secure_uart_top`) maupun `fpga/fpga_wrapper.sv` (**0 warnings, 0 errors**).
4. Kompilasi dan eksekusi simulasi Icarus Verilog (`iverilog -g2012` + `vvp tb/sim.vvp`), menghasilkan berkas bukti gelombang `tb/wave.vcd`, log `tb/sim_log.txt`, serta visualisasi `tb/waveform_simulasi.png` dengan status **7/7 skenario PASS**.

---

## 5.4 Implementasi Wrapper Hardware & Constraints FPGA (`fpga/`)

### 5.4.1 Top-Level Hardware Wrapper (`fpga/fpga_wrapper.sv`)
Agar modul inti `secure_uart_top` dapat langsung berjalan di papan FPGA fisik tanpa menyentuh kode di `src/`, dibuat modul pembungkus `fpga/fpga_wrapper.sv` dengan empat fitur antarmuka fisik:

1. **Parameterisasi Clock Tunggal (`BOARD_CLK_HZ`):** Meneruskan `BOARD_CLK_HZ` (default `50_000_000` untuk DE10-Lite; `100_000_000` untuk Basys 3 / Arty A7) langsung ke parameter `CLK_HZ` pada `secure_uart_top`. Desain tetap berada dalam satu *global clock domain* bebas *clock skew* dengan akurasi baud rate 115.207,37 bps (galat $+0{,}006\%$).
2. **2-FF Reset Synchronizer & Debouncer ~10 ms:** Menormalisasi polaritas tombol reset melalui parameter `RST_ACTIVE_LOW` (`1` untuk tombol *active-low* seperti DE10-Lite `KEY[0]`, `0` untuk tombol *active-high* seperti Basys 3 `btnC` dan Arty A7 `BTN0`), memfilter pantulan mekanis selama 10 ms (`DEBOUNCE_MS = 10`), serta mengeluarkan sinyal `rst_n` bebas *glitch* lewat register khusus `rst_n_q`. Nilai awal flip-flop (`0`) sekaligus berfungsi sebagai *Power-On Reset* otomatis selama 10 ms pertama setelah konfigurasi bitstream.
3. **LED Status Pulse Stretcher (400 ms):** Mendeteksi *rising edge* dari sinyal `led_ack`, `led_err_auth`, dan `led_err_replay`, lalu memperpanjang durasi nyala LED fisik (`led_ack_o`, `led_err_auth_o`, `led_err_replay_o`) selama `STRETCH_MS = 400` ms agar setiap paket yang diproses pada 115.200 bps (~3 ms/paket) menghasilkan kedipan yang jelas teramati oleh mata manusia.
4. **LED Heartbeat ~1 Hz (`led_alive_o`):** Berkedip setiap 0,5 detik (`HALF_SEC_CLKS = BOARD_CLK_HZ / 2`) sebagai indikator visual bahwa bitstream telah terpasang dan osilator clock papan aktif.

### 5.4.2 Pemetaan Pin Multi-Board (`basys3.xdc`, `arty_a7.xdc`, `de10_lite.qsf`)
Untuk fleksibilitas ketersediaan papan laboratorium saat demo, disediakan tiga berkas *pin constraints* siap pakai yang memetakan tepat 8 port I/O `fpga_wrapper` (Tabel 5.3) agar lolos DRC Vivado/Quartus tanpa port tak terkendala (*unconstrained ports*).

**Tabel 5.3 — Pemetaan Pin Multi-Board untuk `fpga_wrapper.sv`**

| Port `fpga_wrapper` | Arah | Digilent Basys 3 (`basys3.xdc`) | Digilent Arty A7 (`arty_a7.xdc`) | Terasic DE10-Lite (`de10_lite.qsf`) |
|---|---|---|---|---|
| **Device / Part** | — | `xc7a35tcpg236-1` (Artix-7) | `xc7a35ticsg324-1L` / `100T` | `10M50DAF484C7G` (MAX 10) |
| **Generics / Parameter** | — | `BOARD_CLK_HZ=100000000`, `RST_ACTIVE_LOW=0` | `BOARD_CLK_HZ=100000000`, `RST_ACTIVE_LOW=0` | `BOARD_CLK_HZ=50000000`, `RST_ACTIVE_LOW=1` |
| `clk_i` | Input | `W5` (100 MHz, `LVCMOS33`) | `E3` (100 MHz, `LVCMOS33`) | `PIN_P11` (50 MHz, `3.3-V LVTTL`) |
| `btn_rst_i` | Input | `U18` (`btnC`, Active-High) | `D9` (`BTN0`, Active-High; alt `C2`) | `PIN_B8` (`KEY[0]`, Schmitt Trigger) |
| `uart_rx_i` | Input | `B18` (`RsRx` FTDI) | `A9` (`uart_txd_in` FTDI) | `PIN_AB5` (`ARDUINO_IO[0]` / USB-TTL TXD) |
| `uart_tx_o` | Output | `A18` (`RsTx` FTDI) | `D10` (`uart_rxd_out` FTDI) | `PIN_AB6` (`ARDUINO_IO[1]` / USB-TTL RXD) |
| `led_ack_o` | Output | `U16` (`LD0`) | `H5` (`LD4`) | `PIN_A8` (`LEDR[0]`) |
| `led_err_auth_o` | Output | `E19` (`LD1`) | `J5` (`LD5`) | `PIN_A9` (`LEDR[1]`) |
| `led_err_replay_o` | Output | `U19` (`LD2`) | `T9` (`LD6`) | `PIN_A10` (`LEDR[2]`) |
| `led_alive_o` | Output | `V19` (`LD3`) | `T10` (`LD7`) | `PIN_B10` (`LEDR[3]`) |

### 5.4.3 Skrip Pengujian Real-Time PC ke FPGA (`fpga/host_uart_test.py`)
Skrip `fpga/host_uart_test.py` berbasis `pyserial` mengimpor langsung *golden model* dari `tb/golden_model.py` untuk menguji papan FPGA secara langsung melalui antarmuka serial (`--port COMx --baud 115200`). Skrip mengirimkan keempat skenario keamanan 17-byte (Normal Encrypt, Normal Decrypt ACK, Tampering `ERR_AUTH`, dan Replay `ERR_REPLAY`) dengan jeda antar-skenario 450 ms agar kedipan LED 400 ms teramati terpisah, mengukur latensi *round-trip* (ms), serta mencetak tabel verifikasi `[PASS]/[FAIL]` otomatis. Skrip juga menyediakan mode `--self-test` (*loopback* lokal terhadap *golden model*) yang telah lulus 4/4 skenario.

---

## 5.5 Implementasi Konfigurasi Aliran ASIC LibreLane (`librelane/`)

Aliran *RTL-to-GDSII* memakai kode RTL `src/*.sv` yang sama persis tanpa modifikasi melalui empat berkas di `librelane/`:

1. **`librelane/config.json`:** Mengatur `DESIGN_NAME = "secure_uart_top"`, daftar empat berkas `VERILOG_FILES` di `../src/`, `CLOCK_PORT = "clk"`, `CLOCK_PERIOD = 20.0` (50 MHz), strategi sintesis `AREA 0`, `FP_CORE_UTIL = 45`, `PL_TARGET_DENSITY_PCT = 55`, *Clock Tree Synthesis* (`CTS_CLK_MAX_WIRE_LENGTH = 250`), serta seluruh tahap *signoff* (`RUN_MAGIC_DRC`, `RUN_KLAYOUT_DRC`, `RUN_KLAYOUT_XOR`, `RUN_LVS`). Konfigurasi turut menyediakan *override* PDK `sky130*` (`20.0 ns`) dan `gf180mcu*` (`25.0 ns`).
2. **`librelane/pin_order.cfg`:** Menempatkan seluruh 9 port top-level pada empat sisi die: sisi Utara (`#N`: `clk`, `rst_n`), Barat (`#W`: `uart_rx_i`), Timur (`#E`: `uart_tx_o`, `busy_o`), dan Selatan (`#S`: `led_ack`, `led_err_auth`, `led_err_replay`, `led_err_hdr`).
3. **`librelane/run.sh` & `librelane/run_librelane_colab.ipynb`:** Skrip otomasi eksekusi LibreLane baik secara lokal (Nix/Docker) maupun di cloud melalui Google Colab (Determinate Systems Nix `--init none` + `librelane`), lengkap dengan ekstraksi metrik ke `librelane/results/sky130A/`.
4. **`librelane/import_colab_results.py`:** Skrip pengimpor otomatis arsip `hasil_librelane_w13.zip` yang mengekstrak `secure_uart_top.gds`, `metrics.json`, `metrics.csv`, dan laporan signoff ke `librelane/results/sky130A/` serta mengisi otomatis tabel metrik di `docs/analisis_asic_dan_perbandingan.md`.

Eksekusi pada PDK **SkyWater `sky130A`** telah berhasil menghasilkan `librelane/results/sky130A/gds/secure_uart_top.gds` dengan `5711` sel standar, $F_{\max} = 57{,}59\text{ MHz}$ (`Setup WNS = +2,637 ns`), daya total `3,2996 mW`, **Magic DRC = 0**, **KLayout DRC = 0**, dan **Netgen LVS Clean (0 errors)**.
