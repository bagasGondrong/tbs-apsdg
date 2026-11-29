# UART with PRESENT-80 Encryption (CTR + CBC-MAC)

**Tugas Besar Aplikasi Sistem Digital (ACK3DAB3)**  
**Peran:** Verification & FPGA Integration Lead (Aldi)  
**Deliverable:** Minggu 11 (W11)  
**Repository:** [https://github.com/bagasGondrong/tbs-apsdg](https://github.com/bagasGondrong/tbs-apsdg)

---

## 1. Deskripsi Proyek

Proyek ini mengimplementasikan subsistem komunikasi serial aman (*Secure UART*) berbasis perangkat keras (FPGA/ASIC) menggunakan cipher blok ultralightweight standar **PRESENT-80** (ISO/IEC 29192-2).

Subsistem ini menjamin tiga pilar keamanan data:
1. **Confidentiality (Kerahasiaan):** Enkripsi simetris menggunakan mode operasi **Counter (CTR)** berbasis PRESENT-80.
2. **Integrity & Authenticity (Integritas & Autentikasi):** Verifikasi keaslian pesan dan header menggunakan **Cipher Block Chaining Message Authentication Code (CBC-MAC)** 32-bit berbasis PRESENT-80.
3. **Replay Protection (Perlindungan Pemutaran Ulang):** Pelacakan nilai *Nonce* 32-bit secara monotonik menaik (*strictly monotonic increasing counter*) untuk mencegah serangan *replay*.

---

## 2. Arsitektur Sistem

Modul top-level `secure_uart_top` mengintegrasikan UART Receiver, UART Transmitter, Finite State Machine (FSM) Pengendali Keamanan, register proteksi *replay*, dan akselerator kriptografi `present80_cipher`.

```mermaid
flowchart LR
    RX["UART RX (rx pin)"] -->|"rx_valid, rx_data[7:0]"| CTRL["Security Controller FSM"]
    CTRL -->|"Start, Plaintext[63:0], Key[79:0]"| PRESENT["PRESENT-80 Cipher Core\n(ISO/IEC 29192-2)"]
    PRESENT -->|"Done, Ciphertext[63:0]"| CTRL
    CTRL -->|"Nonce Check"| REPLAY["Replay Protection Register\n(last_nonce_reg)"]
    CTRL -->|"tx_start, tx_data[7:0]"| TX["UART TX (tx pin)"]
    CTRL --> STATUS["Status Pins\n(status_ack, status_err_auth, status_err_replay)"]
```

### Spesifikasi PRESENT-80 (ISO/IEC 29192-2)
- **Ukuran Blok Data:** 64 bit
- **Ukuran Kunci:** 80 bit (Default Key: `0x0123456789ABCDEF0123`)
- **Jumlah Ronde:** 31 ronde SPN (*Substitution-Permutation Network*) + 1 post-whitening ronde ke-32.
- **Lapisan Substitusi (sBoxLayer):** 16 S-Box 4-bit paralel non-linear:
  `S = [0xC, 0x5, 0x6, 0xB, 0x9, 0x0, 0xA, 0xD, 0x3, 0xE, 0xF, 0x8, 0x4, 0x7, 0x1, 0x2]`
- **Lapisan Permutasi (pLayer):** Permutasi bit $P(i) = (i // 4) + 16 \times (i \pmod 4)$.
- **Latensi Enkripsi Per Blok:** 31 siklus clock (arsitektur iteratif hemat area).

---

## 3. Spesifikasi Protokol Komunikasi UART

Komunikasi UART menggunakan format standar **8N1** (8 data bit, no parity, 1 stop bit) pada baud rate **115.200 bps** dengan clock referensi **50 MHz**.

### A. Format Frame Masukan (17 Byte) - Arah Host ke FPGA
| Offset | Nama Field | Ukuran | Deskripsi |
|---|---|---|---|
| Byte 0 | **Header** | 1 Byte | Kode Operasi: `0xA1` (Encrypt + MAC), `0xA2` (Decrypt + Verify) |
| Byte 1..4 | **Nonce / Counter** | 4 Byte | 32-bit unsigned integer (*big-endian*). Harus lebih besar dari nonce sebelumnya. |
| Byte 5..12 | **Payload** | 8 Byte | 64-bit data blok (*Plaintext* pada `0xA1`, *Ciphertext* pada `0xA2`). |
| Byte 13..16 | **CBC-MAC Tag** | 4 Byte | 32-bit tag autentikasi (diabaikan saat `0xA1`, diverifikasi saat `0xA2`). |

### B. Format Frame Keluaran (13 Byte) - Arah FPGA ke Host
| Offset | Nama Field | Ukuran | Deskripsi |
|---|---|---|---|
| Byte 0 | **Status Code** | 1 Byte | `0x00` = **ACK** (Sukses)<br>`0xE1` = **ERR_AUTH** (Autentikasi/Integritas Gagal)<br>`0xE2` = **ERR_REPLAY** (Serangan Replay Terdeteksi) |
| Byte 1..8 | **Data** | 8 Byte | 64-bit data respons (*Ciphertext* pada `0xA1`, *Plaintext* pada `0xA2`, `0x00` jika error). |
| Byte 9..12 | **CBC-MAC Tag** | 4 Byte | 32-bit tag autentikasi hasil komputasi hardware (`0x00` jika error). |

---

## 4. Port Antarmuka Top-Level (`secure_uart_top`)

### Parameter Modul
| Parameter | Tipe Data | Nilai Default | Deskripsi |
|---|---|---|---|
| `CLK_FREQ` | `int` | `50_000_000` | Frekuensi clock sistem (50 MHz) |
| `BAUD_RATE` | `int` | `115_200` | Kecepatan baud UART (115.200 bps) |
| `KEY` | `logic [79:0]` | `80'h0123456789ABCDEF0123` | Kunci simetris 80-bit PRESENT-80 |

### Port I/O
| Nama Port | Arah | Lebar | Deskripsi |
|---|---|---|---|
| `clk` | Input | 1 bit | Sinyal clock sistem 50 MHz |
| `rst_n` | Input | 1 bit | Asynchronous reset (active-low) |
| `rx` | Input | 1 bit | Saluran serial UART RX (masukan dari host) |
| `tx` | Output | 1 bit | Saluran serial UART TX (keluaran respons ke host) |
| `status_ack` | Output | 1 bit | Indikator hardware aktif tinggi saat status `ACK (0x00)` |
| `status_err_auth` | Output | 1 bit | Indikator hardware aktif tinggi saat status `ERR_AUTH (0xE1)` |
| `status_err_replay` | Output | 1 bit | Indikator hardware aktif tinggi saat status `ERR_REPLAY (0xE2)` |

---

## 5. Struktur Direktori Proyek

```plaintext
tubes-apsisdig/
├── .gitignore               # Konfigurasi pengabaian file build, vcd, vvp, dan temporary
├── README.md                # Dokumentasi arsitektur, antarmuka, protokol, dan panduan simulasi
├── docs/                    # Berkas dokumentasi, laporan, dan diagram sistem
├── fpga/                    # Constraint files (.xdc / .cst) dan skrip sintesis FPGA
├── librelane/               # Konfigurasi alur ASIC / OpenLane / LibreLane
├── src/                     # RTL Source Code (Synthesizable SystemVerilog)
│   ├── present80_cipher.sv  # Inti cipher blok iteratif PRESENT-80 (ISO/IEC 29192-2)
│   ├── uart_rx.sv           # UART 8N1 Receiver dengan mid-bit oversampling
│   ├── uart_tx.sv           # UART 8N1 Transmitter
│   └── secure_uart_top.sv   # Top-level Secure UART Core, FSM, & Replay Protection
└── tb/                      # Testbench & Verification Environment
    ├── golden_model.py      # Golden model Python & generator vektor uji
    ├── test_vectors.hex     # File vektor uji 4 skenario untuk $readmemh
    ├── tb_secure_uart.sv    # Self-checking testbench SystemVerilog
    ├── run_sim.ps1          # Skrip otomatisasi linting & simulasi (PowerShell Windows)
    └── run_sim.sh           # Skrip otomatisasi linting & simulasi (Bash Linux/macOS)
```

---

## 6. Skenario Uji Verifikasi

Sistem verifikasi mencakup 4 skenario uji wajib:

1. **Skenario 1 - Normal Encrypt + Generate MAC (Valid $\rightarrow$ ACK `0x00`):**
   - Perintah `0xA1` dengan Nonce = 1, Plaintext = `0x0123456789ABCDEF`.
   - Menghasilkan Ciphertext terenkripsi CTR dan CBC-MAC tag yang valid. Status keluar `ACK (0x00)`.
2. **Skenario 2 - Normal Decrypt + Verify MAC (Valid $\rightarrow$ ACK `0x00`):**
   - Perintah `0xA2` dengan Nonce = 2, Ciphertext valid, dan CBC-MAC tag valid.
   - Hardware memverifikasi tag CBC-MAC, mendekripsi data menjadi Plaintext semula, dan mengeluarkan status `ACK (0x00)`.
3. **Skenario 3 - Tampering Attack (1 Bit Ciphertext Diubah $\rightarrow$ ERR_AUTH `0xE1`):**
   - Perintah `0xA2` dengan Nonce = 3, namun bit LSB dari ciphertext diubah (diserang).
   - Verifikasi CBC-MAC gagal mendeteksi kecocokan tag. Status keluar `ERR_AUTH (0xE1)`, data dan tag di-nol-kan demi keamanan.
4. **Skenario 4 - Replay Attack (Pengiriman Ulang Nonce Lama $\rightarrow$ ERR_REPLAY `0xE2`):**
   - Paket lama dengan Nonce = 1 dikirim kembali setelah sistem sudah memproses Nonce = 2.
   - Modul Replay Protection mendeteksi $Nonce \le last\_nonce$. Status keluar `ERR_REPLAY (0xE2)`.

---

## 7. Panduan Menjalankan Verifikasi

### Menjalankan Golden Model Python
```bash
python tb/golden_model.py
```
Perintah ini akan menjalankan *self-check* terhadap vektor resmi ISO/IEC 29192-2 Appendix I dan memperbarui berkas `tb/test_vectors.hex`.

### Menjalankan Otomatisasi Simulasi (PowerShell / Windows)
```powershell
powershell -ExecutionPolicy Bypass -File tb/run_sim.ps1
```

### Menjalankan Otomatisasi Simulasi (Bash / Linux / WSL)
```bash
chmod +x tb/run_sim.sh
./tb/run_sim.sh
```
