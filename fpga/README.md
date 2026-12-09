# UART with PRESENT-80 Encryption (CTR + CBC-MAC) — Panduan Implementasi FPGA (W12)

**Perancangan Sistem UART with PRESENT-80 Encryption Menggunakan Mode CTR dan CBC-MAC**  
**Mata Kuliah:** Aplikasi Sistem Digital (ACK3DAB3)  
**PIC:** Aldi (*Verification & FPGA Integration Lead*)

---

## 1. Arsitektur Wrapper Hardware (`fpga/fpga_wrapper.sv`)

Modul `fpga_wrapper` membungkus core portable `secure_uart_top` (`src/secure_uart_top.sv`) agar siap disintesis langsung ke berbagai board FPGA laboratorium tanpa primitif spesifik vendor:

- **Single Clock Domain & Akurasi Baud Rate (`BOARD_CLK_HZ`):**
  Parameter `BOARD_CLK_HZ` diteruskan langsung ke parameter `CLK_HZ` pada `secure_uart_top` (`CLKS_PER_BIT = CLK_HZ / BAUD`):
  - **50 MHz** (DE10-Lite): `CLKS_PER_BIT = 434` $\rightarrow$ 115.207,37 bps (error $+0{,}006\%$).
  - **100 MHz** (Basys 3 / Arty A7): `CLKS_PER_BIT = 868` $\rightarrow$ 115.207,37 bps (error $+0{,}006\%$).
- **2-FF Reset Synchronizer & ~10 ms Push-Button Debouncer:**
  Tombol reset fisik (`btn_rst_i`) dinormalisasi polaritasnya lewat parameter `RST_ACTIVE_LOW`, disinkronkan dengan 2 flip-flop pencegah metastabilitas, difilter selama `DEBOUNCE_MS = 10` ms, lalu dikeluarkan melalui register khusus bebas glitch (`rst_n_q`) sebagai sinyal `rst_n` bagi `secure_uart_top`. Saat FPGA baru diprogram, nilai awal flip-flop (`0`) otomatis menahan sistem dalam kondisi *Power-On Reset* selama 10 ms pertama.
- **LED Status Pulse Stretcher (400 ms):**
  Mendeteksi *rising edge* dari indikator `led_ack`, `led_err_auth`, dan `led_err_replay` milik `secure_uart_top`, lalu memperpanjang nyala `led_ack_o`, `led_err_auth_o`, dan `led_err_replay_o` selama **400 ms** agar setiap paket yang diproses menghasilkan kedipan yang jelas terlihat mata manusia.
- **System Heartbeat (`led_alive_o`):**
  Berkedip pada frekuensi **1 Hz** (0,5 detik ON / 0,5 detik OFF) sebagai bukti visual bahwa bitstream telah terkonfigurasi dan clock board aktif.

---

## 2. Pemilihan File Constraints & Pemetaan Pin Multi-Board

Pilih **satu** file constraints sesuai board FPGA yang digunakan saat demo:

| Fitur / Port Wrapper | Digilent Basys 3 (`basys3.xdc`) | Digilent Arty A7-35T/100T (`arty_a7.xdc`) | Terasic DE10-Lite (`de10_lite.qsf`) |
|---|---|---|---|
| **FPGA Part** | `xc7a35tcpg236-1` | `xc7a35ticsg324-1L` / `xc7a100tcsg324-1` | `10M50DAF484C7G` |
| **Toolchain** | Xilinx / AMD Vivado | Xilinx / AMD Vivado | Intel Quartus Prime |
| **Parameter `BOARD_CLK_HZ`** | `100000000` (100 MHz) | `100000000` (100 MHz) | `50000000` (50 MHz) |
| **Parameter `RST_ACTIVE_LOW`** | `0` (Active-High) | `0` (Active-High) | `1` (Active-Low) |
| `clk_i` | `W5` (100 MHz) | `E3` (100 MHz) | `PIN_P11` (50 MHz) |
| `btn_rst_i` | `U18` (`btnC`) | `D9` (`BTN0`) *(alt: `C2`)* | `PIN_B8` (`KEY[0]`) |
| `uart_rx_i` (PC $\rightarrow$ FPGA) | `B18` (`RsRx` FTDI) | `A9` (`uart_txd_in` FTDI) | `PIN_AB5` (`ARDUINO_IO[0]`)* |
| `uart_tx_o` (FPGA $\rightarrow$ PC) | `A18` (`RsTx` FTDI) | `D10` (`uart_rxd_out` FTDI) | `PIN_AB6` (`ARDUINO_IO[1]`)* |
| `led_ack_o` | `U16` (`LD0`) | `H5` (`LD4`) | `PIN_A8` (`LEDR[0]`) |
| `led_err_auth_o` | `E19` (`LD1`) | `J5` (`LD5`) | `PIN_A9` (`LEDR[1]`) |
| `led_err_replay_o` | `U19` (`LD2`) | `T9` (`LD6`) | `PIN_A10` (`LEDR[2]`) |
| `led_alive_o` (1 Hz) | `V19` (`LD3`) | `T10` (`LD7`) | `PIN_B10` (`LEDR[3]`) |

> \*Catatan DE10-Lite: Board DE10-Lite tidak memiliki chip USB-UART terintegrasi ke pin I/O user (USB-Blaster khusus JTAG). Gunakan modul **USB-to-TTL 3.3V** (CP2102 / FT232RL / CH340 pada mode **3.3V**): hubungkan pin **TXD** dongle ke `ARDUINO_IO[0]` (`PIN_AB5`), pin **RXD** dongle ke `ARDUINO_IO[1]` (`PIN_AB6`), dan **GND** dongle ke **GND** DE10-Lite.

---

## 3. Langkah Sintesis & Pemrograman Bitstream

### A. Alur Xilinx / AMD Vivado (Basys 3 atau Arty A7)
1. Buat project RTL baru di Vivado dan pilih FPGA part sesuai tabel di atas.
2. Tambahkan seluruh file **Design Sources** berikut:
   - `src/present80_engine.sv`
   - `src/uart_rx.sv`
   - `src/uart_tx.sv`
   - `src/secure_uart_top.sv`
   - `fpga/fpga_wrapper.sv` (set sebagai **Top Module**)
3. Tambahkan **satu** file **Constraints**:
   - `fpga/basys3.xdc` **ATAU** `fpga/arty_a7.xdc`
4. **Wajib — Set Parameter Clock 100 MHz & Polaritas Reset Active-High**:
   Jalankan perintah berikut pada **Tcl Console** Vivado sebelum menjalankan Synthesis (atau isi pada menu *Settings $\rightarrow$ Synthesis $\rightarrow$ Generics/Parameters*):
   ```tcl
   set_property generic {BOARD_CLK_HZ=100000000 RST_ACTIVE_LOW=0} [current_fileset]
   ```
5. Klik **Generate Bitstream** (Synthesis $\rightarrow$ Implementation $\rightarrow$ Write Bitstream).
6. Buka **Hardware Manager $\rightarrow$ Open Target $\rightarrow$ Auto Connect $\rightarrow$ Program Device**, lalu pastikan `led_alive_o` (`LD3` pada Basys 3 / `LD7` pada Arty A7) langsung berkedip ~1 Hz.

### B. Alur Intel Quartus Prime (Terasic DE10-Lite)
1. Buat project baru di dalam folder `fpga/` dengan nama `de10_lite` (atau impor `fpga/de10_lite.qsf` melalui *Assignments $\rightarrow$ Import Assignments*).
2. Seluruh path RTL (`../src/*.sv` dan `fpga_wrapper.sv`), parameter (`BOARD_CLK_HZ=50000000`, `RST_ACTIVE_LOW=1`), serta pin `10M50DAF484C7G` sudah terkonfigurasi otomatis di dalam `de10_lite.qsf`.
3. Jalankan **Compile Design** hingga menghasilkan `output_files/de10_lite.sof`.
4. Buka **Programmer**, pilih **USB-Blaster**, muat `de10_lite.sof`, dan klik **Start**. Pastikan `LEDR[3]` berkedip ~1 Hz.

---

## 4. Pengujian Hardware Real-Time dari PC (`fpga/host_uart_test.py`)

### Instalasi Dependensi
```bash
pip install pyserial
```

### Cek Port Serial COM / tty yang Terdeteksi
```bash
python fpga/host_uart_test.py --list-ports
```

### Eksekusi 4 Skenario Uji Keamanan ke Board FPGA
> **Penting sebelum re-run:** Tekan tombol fisik reset (`btn_rst_i`) pada board FPGA terlebih dahulu agar register hardware `last_nonce` kembali ke `0`.

```bash
# Contoh di Windows:
python fpga/host_uart_test.py --port COM3 --baud 115200

# Contoh di Linux:
python fpga/host_uart_test.py --port /dev/ttyUSB1 --baud 115200
```

Skrip akan menjalankan 4 skenario 17-byte TX / 17-byte RX yang sinkron 100% dengan `tb/golden_model.py`:
1. **Normal Encrypt (`0xA1`, Nonce=1):** Memvalidasi respons `0xA2`, ciphertext CTR, dan tag CBC-MAC.
2. **Normal Decrypt (`0xA2`, Nonce=2):** Memvalidasi status `0xC1` (`ACK`) dan pemulihan plaintext (`led_ack_o` menyala 400 ms).
3. **Tampering Attack (`0xA2`, Nonce=3, 1-bit CT flip):** Memvalidasi penolakan `0xE1` (`ERR_AUTH`) (`led_err_auth_o` menyala 400 ms).
4. **Replay Attack (`0xA2`, Nonce=1 diulang):** Memvalidasi penolakan `0xE2` (`ERR_REPLAY`) (`led_err_replay_o` menyala 400 ms).

Untuk uji coba mandiri tanpa board fisik (loopback ke Golden Model):
```bash
python fpga/host_uart_test.py --self-test
```

---

## 5. Template Tabel Laporan Utilisasi & Timing FPGA (Bab VI Laporan)

Salin dan lengkapi tabel berikut pada **Bab VI (Implementasi & Pengujian Hardware FPGA)** berdasarkan *Utilization Report* dan *Timing Summary Report* dari Vivado / Quartus:

### A. Tabel Utilisasi Resource FPGA (`fpga_wrapper` + `secure_uart_top`)
| Parameter / Resource | Digunakan (*Used*) | Tersedia (*Available*) | Persentase Utilisasi (%) | Keterangan |
|---|---:|---:|---:|---|
| **Target Board & Device** | — | — | — | Contoh: Basys 3 (`XC7A35T-1CPG236C`) |
| **Slice LUTs / Logic Elements** | `...` | `20,800` | `... %` | Datapath PRESENT-80 + FSM + Wrapper |
| **Slice Registers (Flip-Flops)** | `...` | `41,600` | `... %` | State cipher, buffer 136-bit, counter |
| **Block RAM (BRAM / M9K)** | `0` | `50` | `0.00 %` | S-Box PRESENT-80 murni kombinasional |
| **DSP Slices** | `0` | `90` | `0.00 %` | Tanpa operasi aritmetika perkalian |
| **Bonded IOBs (Pins)** | `8` | `106` | `7.55 %` | `clk`, `rst`, `rx`, `tx`, 4x `led` |

### B. Tabel Analisis Timing & Frekuensi Maksimum
| Metrik Timing | Nilai Hasil Implementasi | Rumus / Catatan |
|---|---:|---|
| **Target Clock Frequency ($f_{\text{clk}}$)** | `... MHz` | `100.00 MHz` ($T_{\text{clk}} = 10{,}000\text{ ns}$) atau `50.00 MHz` ($20{,}000\text{ ns}$) |
| **Worst Negative Slack (WNS)** | `+ ... ns` | Wajib bernilai positif ($\text{WNS} \ge 0\text{ ns}$) |
| **Worst Hold Slack (WHS)** | `+ ... ns` | Wajib bernilai positif ($\text{WHS} \ge 0\text{ ns}$) |
| **Estimated Max Frequency ($F_{\max}$)** | `... MHz` | $F_{\max} = \dfrac{1000}{T_{\text{clk}} - \text{WNS}}$ |
| **Rata-Rata Latensi Round-Trip UART** | `... ms` | Diukur dari output `host_uart_test.py` (34 byte @ 115200 bps $\approx 3\text{--}5\text{ ms}$) |
