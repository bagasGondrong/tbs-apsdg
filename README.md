# UART with PRESENT-80 Encryption (CTR + CBC-MAC)

**Perancangan Sistem UART with PRESENT-80 Encryption Menggunakan Mode CTR dan CBC-MAC**  
**Tugas Besar Aplikasi Sistem Digital (ACK3DAB3)**  
**Repositori Resmi:** [https://github.com/bagasGondrong/tbs-apsdg](https://github.com/bagasGondrong/tbs-apsdg)

---

## 1. Pembagian Peran Tim & Struktur Tanggung Jawab

Setiap anggota tim memiliki wilayah kerja repositori dan tanggung jawab spesifik (*Strict Workspace Boundaries*):

| Anggota Tim | Peran | Wilayah Kerja (*Directory Scope*) | Tanggung Jawab Utama |
|---|---|---|---|
| **Alwi** | RTL & Architecture Lead | `src/`, `docs/` (diagram) | Desain RTL SystemVerilog synthesizable dan portable, bebas latch dan tanpa primitif vendor (`present80_engine.sv`, `uart_rx.sv`, `uart_tx.sv`, `secure_uart_top.sv`). Mengunci spesifikasi I/O top-level dan format paket 17 byte, serta menyusun block diagram, diagram datapath-control, state diagram FSM, dan tabel antarmuka serta parameter modul. |
| **Aldi** | Verification & FPGA Integration Lead | `tb/`, `fpga/`, `README.md`, `.gitignore` | Python Golden Model, vektor uji, SystemVerilog self-checking testbench (7 skenario termasuk *full FSM coverage*), skrip otomasi simulasi (W11), serta wrapper hardware FPGA, multi-board pin constraints, dan skrip pengujian UART real-time (W12). |
| **Bagas** | ASIC Physical Design & Signoff Lead | `librelane/`, `docs/analisis_asic_dan_perbandingan.md` | Konfigurasi & otomasi aliran RTL-to-GDSII LibreLane (`sky130A` & `gf180mcuD`), IO pin placement, signoff DRC/LVS, serta analisis & perbandingan FPGA vs ASIC untuk Bab VI (W13). |

### Checklist Status Sinkronisasi Deliverable (W11 – W13)
- [x] **W11 (Verification — Aldi):** Golden Model ISO/IEC 29192-2, `test_vectors.hex` (136B), self-checking testbench 7 skenario (*100% FSM state coverage*), `run_sim.ps1` & `run_sim.sh` (Verilator lint-clean + Icarus Verilog PASS).
- [x] **W12 (RTL, Diagram & FPGA — Alwi & Aldi):** RTL portable `src/*.sv` + diagram `docs/*.svg/*.png` terkunci; `fpga_wrapper.sv` (lint-clean), `basys3.xdc`, `arty_a7.xdc`, `de10_lite.qsf`, `host_uart_test.py`, dan `fpga/README.md` siap demo.
- [x] **W13 (ASIC LibreLane — Bagas):** `librelane/config.json` (20.0 ns / 50 MHz), `librelane/pin_order.cfg` (9/9 port sinkron), `librelane/run.sh` (auto-collect GDS & signoff summary), `librelane/README.md`, dan template `docs/analisis_asic_dan_perbandingan.md` siap dieksekusi (*zero-config-edit*).

---

## 2. Arsitektur Sistem

Modul top-level `secure_uart_top` mengintegrasikan UART Receiver, UART Transmitter, Finite State Machine (FSM) Pengendali Keamanan, register proteksi *replay*, dan akselerator kriptografi cipher blok **PRESENT-80** (ISO/IEC 29192-2).

```mermaid
flowchart LR
    RX["UART RX (uart_rx_i)"] -->|"rx_valid, rx_data[7:0]"| CTRL["Security Controller FSM"]
    CTRL -->|"start, block_in[63:0], key_in[79:0]"| PRESENT["present80_engine\n(PRESENT-80, ISO/IEC 29192-2)"]
    PRESENT -->|"busy, done, block_out[63:0]"| CTRL
    CTRL -->|"Nonce Check"| REPLAY["Replay Protection Register\n(last_nonce)"]
    CTRL -->|"tx_start, tx_byte[7:0]"| TX["UART TX (uart_tx_o)"]
    CTRL --> STATUS["Status Pins\n(led_ack, led_err_auth, led_err_replay, led_err_hdr, busy_o)"]
```

Security Controller dirancang sebagai FSM berbasis enum dengan 7 state, dengan pemisahan datapath (CTR, CBC-MAC) dan control path:

- `S_RX`: menerima 17 byte frame dari UART RX
- `S_DECODE`: memeriksa header dan memuat payload
- `S_KS`: memanggil engine untuk keystream CTR
- `S_MAC1`: blok pertama CBC-MAC
- `S_MAC2`: blok kedua CBC-MAC
- `S_CHECK`: menyusun balasan (enkripsi) atau memverifikasi tag dan nonce (dekripsi)
- `S_TX`: mengirim balasan 17 byte lewat UART TX

Seluruh logika sekuensial memakai `always_ff` dan kombinasional memakai `always_comb`, tanpa latch dan tanpa primitif vendor.

### Diagram Arsitektur

**1. Alur pemrosesan paket**

![Alur pemrosesan paket](docs/block_diagram_secure_uart.png)

**2. Partisi datapath dan control path**

![Diagram datapath dan control path](docs/diagram_datapath_control.png)

**3. FSM 7-state**

![Diagram keadaan FSM](docs/fsm_secure_uart.png)

Versi vektor (SVG, bisa diedit di draw.io atau Inkscape): `docs/block_diagram_secure_uart.svg`, `docs/diagram_datapath_control.svg`, `docs/fsm_secure_uart.svg`.

### Karakteristik Kriptografi PRESENT-80 (ISO/IEC 29192-2):
- **Ukuran Blok Data:** 64 bit
- **Ukuran Kunci:** 80 bit (Default Key: `0x0123456789ABCDEF0123`)
- **Jumlah Ronde:** 31 ronde SPN (*Substitution-Permutation Network*) + 1 post-whitening ronde ke-32.
- **Lapisan Substitusi (sBoxLayer):** 16 S-Box 4-bit paralel:
  `S = [0xC, 0x5, 0x6, 0xB, 0x9, 0x0, 0xA, 0xD, 0x3, 0xE, 0xF, 0x8, 0x4, 0x7, 0x1, 0x2]`
- **Lapisan Permutasi (pLayer):** $P(i) = (i // 4) + 16 \times (i \pmod 4)$.
- **Implementasi Engine (`present80_engine`):** Iteratif, satu ronde per clock, dengan FSM internal 3 state (`E_IDLE`, `E_ROUND`, `E_FINAL`). Latensi dari `start` sampai `done` adalah 33 clock (31 ronde plus XOR kunci akhir). `start` diabaikan saat `busy`, dan `block_out` tetap valid setelah pulsa `done`.
- **Anti-replay:** bukan fungsi mode CTR maupun CBC-MAC, melainkan register `last_nonce` di sisi penerima. Paket `0xA2` diterima hanya jika tag sah dan $Nonce > last\_nonce$.

---

## 3. Spesifikasi Protokol Komunikasi UART

Komunikasi UART menggunakan format standar **8N1** (8 data bit, no parity, 1 stop bit) pada baud rate **115.200 bps** dengan clock referensi **50 MHz**.

### A. Format Frame Masukan (17 Byte) - Host ke FPGA
| Offset | Nama Field | Ukuran | Deskripsi |
|---|---|---|---|
| Byte 0 | **Header** | 1 Byte | `0xA1`: Encrypt + Generate MAC<br>`0xA2`: Decrypt + Verify MAC<br>Header lain: ditolak dengan `ERR_HDR (0xE3)` |
| Byte 1..4 | **Nonce / Counter** | 4 Byte | 32-bit big-endian. Pada `0xA2`, harus lebih besar dari nonce terakhir yang diterima ($Nonce > last\_nonce$, reset = 0). |
| Byte 5..12 | **Payload** | 8 Byte | 64-bit blok (*Plaintext* pada `0xA1`, *Ciphertext* pada `0xA2`). |
| Byte 13..16 | **CBC-MAC Tag** | 4 Byte | 32-bit tag (diabaikan pada `0xA1`, diverifikasi pada `0xA2`). |

### B. Format Frame Keluaran (17 Byte) - FPGA ke Host
| Offset | Nama Field | Ukuran | Deskripsi |
|---|---|---|---|
| Byte 0 | **Header / Status** | 1 Byte | `0xA2` = respons sukses untuk `0xA1` (Encrypt)<br>`0xC1` = **ACK** untuk `0xA2` (Decrypt sukses)<br>`0xE1` = **ERR_AUTH** (tag tidak cocok)<br>`0xE2` = **ERR_REPLAY** (nonce lama)<br>`0xE3` = **ERR_HDR** (header tidak dikenal) |
| Byte 1..4 | **Nonce** | 4 Byte | Nonce yang sama dengan masukan (`0x00000000` jika error). |
| Byte 5..12 | **Data** | 8 Byte | *Ciphertext* untuk `0xA1`, *Plaintext* untuk `0xA2`, `0x00` jika error. |
| Byte 13..16 | **CBC-MAC Tag** | 4 Byte | Tag hasil hardware untuk `0xA1`; `0x00` untuk ACK `0xA2` dan saat error. |

Tag adalah 32 bit teratas dari E(block2), dengan CTR block = {nonce, 32'h1} dan MAC block1 = {8'hA2, nonce, 24'h0}. Verifikasi tag dilakukan sebelum cek replay, sehingga paket yang dimanipulasi menghasilkan `0xE1`. Sistem half-duplex: byte yang masuk saat balasan dikirim diabaikan.

---

## 4. Port Antarmuka Top-Level (`secure_uart_top`)

### Parameter Modul
| Parameter | Tipe Data | Nilai Default | Deskripsi |
|---|---|---|---|
| `CLK_HZ` | `int` | `50_000_000` | Frekuensi clock sistem (50 MHz) |
| `BAUD` | `int` | `115_200` | Kecepatan baud UART |
| `KEY` | `logic [79:0]` | `80'h0123_4567_89AB_CDEF_0123` | Kunci simetris PRESENT-80 (kunci demo) |

![Tabel parameter modul](docs/tabel_parameter_modul.png)

### Port I/O
| Nama Port | Arah | Lebar | Deskripsi |
|---|---|---|---|
| `clk` | Input | 1 bit | Clock sistem 50 MHz |
| `rst_n` | Input | 1 bit | Asynchronous reset (active-low) |
| `uart_rx_i` | Input | 1 bit | Serial UART RX dari host |
| `uart_tx_o` | Output | 1 bit | Serial UART TX ke host |
| `led_ack` | Output | 1 bit | Aktif tinggi: frame A2 terakhir diterima (ACK `0xC1`) |
| `led_err_auth` | Output | 1 bit | Aktif tinggi: frame A2 terakhir gagal cek MAC (`0xE1`) |
| `led_err_replay` | Output | 1 bit | Aktif tinggi: frame A2 terakhir nonce basi (`0xE2`) |
| `led_err_hdr` | Output | 1 bit | Aktif tinggi: frame terakhir header tidak dikenal (`0xE3`) |
| `busy_o` | Output | 1 bit | Aktif tinggi saat memproses atau mengirim frame |

![Tabel antarmuka modul](docs/tabel_antarmuka_modul.png)

---

## 5. Struktur Direktori Proyek

```plaintext
tubes-apsisdig/
├── .gitignore               # Konfigurasi pengabaian file build, vcd, vvp, dan temporary
├── README.md                # Dokumentasi arsitektur, peran tim, dan panduan simulasi
├── docs/                    # [Alwi & Bagas] Diagram arsitektur RTL, bab laporan, & analisis ASIC Bab VI
│   ├── ai_use_statement.md
│   ├── analisis_asic_dan_perbandingan.md
│   ├── bab2_landasan_teori.md
│   ├── bab5_implementasi.md
│   ├── block_diagram_secure_uart.png / .svg
│   ├── diagram_datapath_control.png / .svg
│   ├── fsm_secure_uart.png / .svg
│   ├── tabel_antarmuka_modul.png / .svg
│   ├── tabel_parameter_modul.png / .svg
│   └── .gitkeep
├── fpga/                    # [Aldi] Implementasi Hardware FPGA & Pengujian Real-Time (W12)
│   ├── fpga_wrapper.sv      # Top-level FPGA wrapper (2-FF sync, 10 ms debounce, 400 ms LED stretch, 1 Hz heartbeat)
│   ├── basys3.xdc           # Pin constraints Digilent Basys 3 (Artix-7, 100 MHz)
│   ├── arty_a7.xdc          # Pin constraints Digilent Arty A7-35T/100T (Artix-7, 100 MHz)
│   ├── de10_lite.qsf        # Pin assignments Terasic DE10-Lite (MAX 10, 50 MHz)
│   ├── host_uart_test.py    # Skrip pengujian real-time PC <-> FPGA via PySerial
│   ├── README.md            # Panduan sintesis Vivado/Quartus & template tabel laporan W12
│   └── .gitkeep
├── librelane/               # [Bagas] Aliran ASIC RTL-to-GDSII LibreLane (W13)
│   ├── config.json          # Konfigurasi LibreLane (secure_uart_top, 20.0 ns, sky130A & gf180mcuD)
│   ├── pin_order.cfg        # IO pin placement (seluruh 9 port secure_uart_top)
│   ├── run.sh               # Runner otomatis (CLI/Docker) + kolektor log & GDS signoff
│   ├── README.md            # Panduan eksekusi LibreLane, baca log Yosys/OpenSTA, & KLayout
│   └── .gitkeep
├── src/                     # [Alwi] RTL Source Code SystemVerilog (RTL & Architecture Lead)
│   ├── present80_engine.sv  # Mesin cipher PRESENT-80 (31 ronde, iteratif)
│   ├── secure_uart_top.sv   # Top-level: datapath CTR/CBC-MAC + FSM 7-state
│   ├── uart_rx.sv           # Penerima serial 115200 bps
│   ├── uart_tx.sv           # Pengirim serial 115200 bps
│   └── .gitkeep
└── tb/                      # [Aldi] Verification Environment (Verification Lead)
    ├── golden_model.py      # Golden Model Python & generator test vector
    ├── gen_vectors.py       # Generator test vector sesuai format RTL (frame 17 byte)
    ├── test_vectors.hex     # Vektor uji 4 skenario (34 byte/skenario) untuk $readmemh
    ├── tb_secure_uart.sv    # Self-checking SystemVerilog testbench
    ├── run_sim.ps1          # Skrip otomatisasi linting & simulasi (PowerShell Windows)
    ├── run_sim.sh           # Skrip otomatisasi linting & simulasi (Bash Linux/macOS)
    └── view.gtkw            # Konfigurasi tampilan waveform GTKWave
```

---

## 6. Skenario Uji Verifikasi

Sistem verifikasi mencakup 7 skenario uji di `tb/tb_secure_uart.sv` (4 skenario vektor kripto dari `tb/gen_vectors.py` / `tb/golden_model.py` + 3 skenario uji kontrol FSM):

1. **Skenario 1 - Normal Encrypt + Generate MAC (Valid $\rightarrow$ respons `0xA2`):**
   - Perintah `0xA1`, Nonce = 1, Plaintext = `0x0123456789ABCDEF`.
   - Menghasilkan Ciphertext CTR dan tag CBC-MAC yang valid. Balasan berheader `0xA2`, tidak ada LED status yang menyala.
2. **Skenario 2 - Normal Decrypt + Verify MAC (Valid $\rightarrow$ ACK `0xC1`):**
   - Perintah `0xA2`, Nonce = 2, Ciphertext dan tag CBC-MAC valid.
   - Hardware memverifikasi tag CBC-MAC, mendekripsi data menjadi Plaintext semula, dan mengeluarkan status `ACK (0xC1)`. `led_ack` menyala.
3. **Skenario 3 - Tampering Attack (1 Bit Ciphertext Diubah $\rightarrow$ ERR_AUTH `0xE1`):**
   - Perintah `0xA2`, Nonce = 3, bit LSB ciphertext dimanipulasi.
   - Verifikasi CBC-MAC mendeteksi ketidaksesuaian tag. Status keluar `ERR_AUTH (0xE1)`, 16 byte sisanya bernilai nol.
4. **Skenario 4 - Replay Attack (Pengiriman Ulang Nonce Lama $\rightarrow$ ERR_REPLAY `0xE2`):**
   - Paket valid dengan Nonce = 1 dikirim ulang saat nonce terakhir yang diterima sudah bernilai 2 (tag tetap valid, karena RTL memeriksa tag sebelum nonce).
   - Proteksi Replay mendeteksi $Nonce \le last\_nonce$. Status keluar `ERR_REPLAY (0xE2)`, 16 byte sisanya bernilai nol.
5. **Skenario 5 - Unknown Header (`0xFF` $\rightarrow$ ERR_HDR `0xE3`):**
   - Memverifikasi cabang `default` pada state `S_DECODE` dan sinyal `led_err_hdr`.
6. **Skenario 6 - Inter-Byte Timeout Recovery (`S_RX`):**
   - Mengirim frame parsial 3 byte lalu diam $> 20 \times \text{CLKS\_PER\_BIT}$ untuk memastikan `S_RX` membuang frame macet dan pulih menerima frame valid berikutnya.
7. **Skenario 7 - Active-Low Reset (`rst_n`) & Nonce Clearing:**
   - Memverifikasi reset asinkron membersihkan seluruh LED status, status `busy_o`, dan mengembalikan `last_nonce` ke `0`.

---

## 7. Panduan Menjalankan Verifikasi

Semua perintah dijalankan dari **root repositori** (path `tb/test_vectors.hex` dan `tb/wave.vcd` bersifat relatif terhadap root).

### 1. Membuat & Memvalidasi Vektor Uji
```bash
python tb/golden_model.py
python tb/gen_vectors.py
```
Kedua perintah memvalidasi PRESENT-80 terhadap 4 vektor uji resmi ISO/IEC 29192-2 Appendix I dan menghasilkan `tb/test_vectors.hex` (136 byte: 17 byte masukan + 17 byte keluaran per skenario, sinkron 100% dengan `src/secure_uart_top.sv`).

### 2. Menjalankan Simulasi Manual (Verilator)
```bash
verilator --lint-only -Wall -Wno-DECLFILENAME --top-module secure_uart_top src/*.sv
verilator --binary --timing --trace -Wno-fatal -Wno-lint --top-module tb_secure_uart -Mdir tb/obj src/*.sv tb/tb_secure_uart.sv
./tb/obj/Vtb_secure_uart
```
Hasil yang benar: `ALL 7 TEST SCENARIOS PASSED SUCCESSFULLY!`.

### 3. Menjalankan Otomasi Simulasi di Windows (PowerShell)
```powershell
.\tb\run_sim.ps1
```

### 4. Menjalankan Otomasi Simulasi di Linux / WSL (Bash)
```bash
chmod +x tb/run_sim.sh
./tb/run_sim.sh
```

---

## 8. Implementasi & Pengujian Hardware FPGA (Deliverable W12)

Seluruh berkas integrasi hardware FPGA untuk demo Minggu 12 tersedia di direktori `fpga/` (lihat panduan lengkap dan template tabel Bab VI di [`fpga/README.md`](fpga/README.md)):

- **`fpga/fpga_wrapper.sv`:** Top-level synthesizable untuk board fisik yang meng-instantiate `secure_uart_top` pada domain clock tunggal (`BOARD_CLK_HZ`), dilengkapi *2-FF reset synchronizer* + *debouncer* ~10 ms (`RST_ACTIVE_LOW` dapat dikonfigurasi), *LED status pulse stretcher* 400 ms (`led_ack_o`, `led_err_auth_o`, `led_err_replay_o`), dan *heartbeat* ~1 Hz (`led_alive_o`).
- **Multi-Board Constraints Siap Pakai:**
  - `fpga/basys3.xdc`: Digilent Basys 3 (Artix-7 `XC7A35T`, clock 100 MHz `W5`, FTDI UART `B18`/`A18`, `btnC` `U18`, LED `U16`/`E19`/`U19`/`V19`).
  - `fpga/arty_a7.xdc`: Digilent Arty A7-35T/100T (clock 100 MHz `E3`, FTDI UART `A9`/`D10`, `BTN0` `D9`, LED `H5`/`J5`/`T9`/`T10`).
  - `fpga/de10_lite.qsf`: Terasic DE10-Lite (MAX 10 `10M50DAF484C7G`, clock 50 MHz `P11`, Arduino UART `AB5`/`AB6`, `KEY0` `B8`, LED `A8`/`A9`/`A10`/`B10`).
- **`fpga/host_uart_test.py`:** Skrip Python berbasis `pyserial` untuk menguji 4 skenario keamanan langsung ke board FPGA lewat kabel USB-UART dan mencetak tabel latensi serta dump byte TX/RX:
  ```bash
  python fpga/host_uart_test.py --list-ports
  python fpga/host_uart_test.py --port COM3 --baud 115200
  python fpga/host_uart_test.py --self-test
  ```
- **Hasil kompilasi (Quartus Prime 25.1std, DE10-Lite):** 1.291 dari 49.760 LE (3%), 946 register, 0 memory bits, 0 multiplier. Fmax 98,32 MHz (model Slow 1200mV 85C), setup slack +10,535 ns, hold slack +0,305 ns.

---

## 9. Implementasi ASIC RTL-to-GDSII dengan LibreLane (Deliverable W13)

Aliran physical design ASIC menggunakan RTL yang **sama persis** dari `src/*.sv` tanpa modifikasi khusus ASIC (lihat panduan lengkap di [`librelane/README.md`](librelane/README.md) dan template laporan di [`docs/analisis_asic_dan_perbandingan.md`](docs/analisis_asic_dan_perbandingan.md)):

- **`librelane/config.json`:** `DESIGN_NAME = "secure_uart_top"`, `CLOCK_PORT = "clk"`, `CLOCK_PERIOD = 20.0` (50 MHz), target PDK `sky130A` dan `gf180mcuD`, serta signoff DRC/LVS aktif.
- **`librelane/pin_order.cfg`:** Memetakan seluruh 9 port top-level `secure_uart_top` (`clk`, `rst_n`, `uart_rx_i`, `uart_tx_o`, `busy_o`, `led_ack`, `led_err_auth`, `led_err_replay`, `led_err_hdr`).
- **Menjalankan Aliran ASIC:**
  ```bash
  cd librelane
  chmod +x run.sh
  ./run.sh
  ```
- **Hasil sky130A (signoff):** 5.711 sel standar akhir (termasuk 1.299 tap cell dan 1.292 buffer timing), 772 flip-flop, die 313,5 × 324,2 µm, setup slack terburuk +2,637 ns (periode 20 ns), daya sekitar 3,3 mW. DRC Magic dan KLayout 0, LVS 0 error, antenna 0. Run gf180mcuD belum dijalankan.
