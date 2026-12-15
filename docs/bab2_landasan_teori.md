# BAB II — LANDASAN TEORI

**Proyek:** UART with PRESENT-80 Encryption (CTR + CBC-MAC)  
**Judul Laporan:** Perancangan Sistem UART with PRESENT-80 Encryption Menggunakan Mode CTR dan CBC-MAC  
**PIC Penulisan:** Aldi (*Anggota 2 — Verification & FPGA Integration Lead*)  
**Standar Format Lampiran Word:** Times New Roman 12 pt, spasi 1,5, margin 4-3-3-3 cm (kiri-atas-kanan-bawah), kode HDL Courier New 10 pt.

---

## 2.1 Alur Perancangan Digital RTL-to-GDSII

Perancangan rangkaian digital modern mengadopsi metodologi *single-source portable RTL* di mana deskripsi perangkat keras (*Register-Transfer Level*) yang sama diverifikasi melalui simulasi fungsional, diuji secara fisik pada papan *Field-Programmable Gate Array* (FPGA), dan kemudian diimplementasikan menjadi tata letak fisik *Application-Specific Integrated Circuit* (ASIC) dalam format *Graphic Data System II* (GDSII). Pemisahan tegas antara modul inti portabel (*portable core*) dan pembungkus spesifik papan (*vendor wrapper*) menjamin tidak adanya ketergantungan pada primitif vendor tertentu (seperti PLL, BRAM, atau I/O buffer eksklusif) di dalam inti rancangan.

Secara umum, alur *RTL-to-GDSII* terdiri atas tahapan-tahapan berikut:

1. **Spesifikasi dan Mikroarsitektur:** Penentuan fungsi sistem, antarmuka pin I/O, frekuensi clock target, partisi *datapath* dan *control path*, serta pembangunan *golden model* matematis untuk menghasilkan vektor uji referensi.
2. **Pengkodean RTL & Verifikasi Fungsional:** Penulisan deskripsi RTL yang dapat disintesis (*synthesizable*) menggunakan Verilog/SystemVerilog, pemeriksaan aturan kode (*linting*) dengan Verilator, serta simulasi otomatis menggunakan *self-checking testbench* untuk memastikan kesesuaian bit demi bit terhadap *golden model*.
3. **Sintesis Logika (*Logic Synthesis*):** Transformasi kode RTL menjadi *gate-level netlist* yang tersusun atas sel standar (*standard cells*) dari *Process Design Kit* (PDK) target (misalnya menggunakan Yosys pada alur ASIC atau Vivado/Quartus pada alur FPGA).
4. **Implementasi Fisik (*Place & Route*):** Penentuan ukuran *die* dan *core* (*floorplanning*), penempatan pin I/O (*IO placement*), penyusunan sel standar (*placement*), sintesis pohon clock (*Clock Tree Synthesis* / CTS) untuk meminimalkan *clock skew*, serta penyambungan jalur metal (*global* dan *detailed routing*).
5. **Analisis Timing Statis (*Static Timing Analysis* / STA) dan Daya:** Verifikasi kondisi *setup* dan *hold* (*Worst Negative Slack* / WNS dan *Total Negative Slack* / TNS) pada frekuensi clock target serta estimasi daya internal, *switching*, dan *leakage*.
6. **Verifikasi Fisik (*Physical Signoff*):** Pemeriksaan *Design Rule Check* (DRC) untuk kepatuhan aturan geometri fabrikasi, *Layout Versus Schematic* (LVS) untuk memastikan kesetaraan topologi layout terhadap *netlist*, serta pemeriksaan efek antena sebelum ekspor berkas akhir `.gds`.

---

## 2.2 Teknologi CMOS, Sel Standar (*Standard Cell*), dan PDK Terbuka

Rangkaian terpadu digital modern dibangun di atas teknologi *Complementary Metal-Oxide-Semiconductor* (CMOS) yang memadukan transistor pMOS (*pull-up network*) dan nMOS (*pull-down network*). Keunggulan utama CMOS adalah konsumsi daya statis yang sangat rendah karena dalam kondisi mantap tidak terdapat jalur arus langsung antara catu daya ($V_{DD}$) dan ground ($V_{SS}$). Konsumsi daya total pada rangkaian CMOS dirumuskan oleh Persamaan (2.1):

$$P_{\text{total}} = P_{\text{dinamis}} + P_{\text{statis}} = \left(\alpha \, C_L \, V_{DD}^2 \, f_{\text{clk}} + P_{\text{sc}}\right) + I_{\text{leak}} \, V_{DD}$$

dengan $\alpha$ adalah faktor aktivitas (*switching activity*), $C_L$ kapasitansi beban, $V_{DD}$ tegangan suplai, $f_{\text{clk}}$ frekuensi clock, $P_{\text{sc}}$ daya hubung singkat (*short-circuit/internal power*), dan $I_{\text{leak}}$ arus bocor (*leakage current*).

Untuk mempercepat proses perancangan ASIC, fungsi gerbang dasar (INV, NAND, NOR, XOR, MUX, hingga *D-Flip-Flop*) disediakan dalam pustaka **sel standar (*standard cell library*)** dengan tinggi baris seragam agar dapat ditempatkan otomatis oleh perangkat lunak *Place & Route*. Kumpulan pustaka sel standar, model timing (`.lib`), aturan fisik (`.lef`), dan aturan verifikasi DRC/LVS dikemas dalam sebuah **Process Design Kit (PDK)**.

Pada proyek ini digunakan PDK terbuka (*open-source PDK*) yang telah terbukti secara silikon (*silicon-proven*):

- **SkyWater `sky130A` (130 nm):** PDK CMOS 130 nm hasil kolaborasi SkyWater Technology dan Google dengan pustaka kepadatan tinggi `sky130_fd_sc_hd` (tegangan inti nominal 1,8 V, 5 lapisan metal routing `met1`–`met5`).
- **GlobalFoundries `gf180mcuD` (180 nm):** PDK CMOS 180 nm terbuka dengan pustaka `gf180mcu_fd_sc_mcu7t5v0` sebagai opsi pembanding lintas-PDK (*cross-PDK comparison*).

---

## 2.3 Bahasa Deskripsi Perangkat Keras SystemVerilog dan FSM

SystemVerilog (IEEE 1800-2012) merupakan ekstensi dari Verilog yang meningkatkan keandalan rancangan *synthesizable* melalui konstruksi eksplisit yang mencegah kesalahan sintesis klasik:

1. **`always_ff` untuk Logika Sekuensial:** Wajib menggunakan penugasan non-blokir (`<=`) guna memodelkan register (*flip-flop*) secara deterministik dan menghindari kondisi balapan (*race condition*) antar-register saat tepi aktif clock.
2. **`always_comb` untuk Logika Kombinasional:** Wajib menggunakan penugasan blokir (`=`) dengan daftar sensitivitas otomatis oleh kompiler serta memastikan seluruh cabang kondisi memiliki nilai default agar tidak memicu *unintended latch*.
3. **Tipe Data `logic` dan `enum` FSM:** Penggunaan tipe enumerasi (`typedef enum logic [N-1:0]`) untuk *Finite State Machine* (FSM) membuat transisi state terbaca jelas pada simulasi gelombang dan mempermudah optimasi *state encoding* saat sintesis.

Pada perancangan sistem digital, pemisahan antara **Datapath** (unit pemrosesan data seperti register *shift*, operasi XOR, S-Box, dan permutasi bit) dan **Control Path** (FSM yang mengatur kapan sinyal `start`, `valid`, dan pembaruan register diaktifkan) mempermudah verifikasi fungsional, pelacakan *critical path*, serta skalabilitas desain.

---

## 2.4 Arsitektur FPGA dan Pola *Vendor Wrapper*

*Field-Programmable Gate Array* (FPGA) adalah perangkat semikonduktor yang dapat dikonfigurasi ulang di lapangan. Blok penyusun utama FPGA meliputi:

- **Configurable Logic Block (CLB) / Logic Element (LE):** Mengandung *Look-Up Table* (LUT) untuk mengimplementasikan fungsi kombinasional sembarang dan *Flip-Flop* (FF) untuk penyimpanan sekuensial.
- **Programmable Interconnect & Clock Network:** Jaringan routing terprogram dan jalur distribusi clock global (*BUFG* pada Xilinx Artix-7 atau *Global Clock Network* pada Intel MAX 10) untuk meminimalkan *clock skew*.
- **Input/Output Block (IOB):** Antarmuka pin fisik yang mendukung berbagai standar tegangan seperti `LVCMOS33` (3,3 V) dan `3.3 V SCHMITT TRIGGER`.

Untuk menjaga portabilitas kode antara target FPGA dan ASIC, diterapkan pola **Vendor Wrapper**: seluruh mekanisme spesifik papan—seperti sinkronisasi tombol reset fisik (2-FF *synchronizer* dan *debouncer* 10 ms), *pulse stretcher* LED 400 ms agar kedipan status terlihat mata manusia, LED *heartbeat* 1 Hz, serta pemetaan pin `.xdc`/`.qsf`—ditempatkan secara eksklusif di `fpga/fpga_wrapper.sv`, sementara `src/secure_uart_top.sv` tetap 100% portabel.

---

## 2.5 Protokol Komunikasi Serial UART (8N1)

*Universal Asynchronous Receiver-Transmitter* (UART) merupakan protokol komunikasi serial asinkron titik-ke-titik tanpa jalur clock terpisah. Kedua sisi komunikasi menyepakati laju simbol (*baud rate*) yang identik, yaitu **115.200 bps** dengan format bingkai standar **8N1** (1 *start bit* berlogika `0`, 8 *data bit* dikirim *LSB-first*, tanpa bit paritas, dan 1 *stop bit* berlogika `1`).

Jumlah siklus clock sistem per satu bit UART dihitung melalui Persamaan (2.2):

$$\text{CLKS\_PER\_BIT} = \left\lfloor \frac{f_{\text{clk}}}{\text{BAUD}} \right\rfloor$$

- Pada frekuensi clock **50 MHz** (Terasic DE10-Lite dan target ASIC LibreLane): $\text{CLKS\_PER\_BIT} = 50.000.000 / 115.200 = 434$ siklus clock (laju aktual 115.207,37 bps, galat $+0{,}006\%$).
- Pada frekuensi clock **100 MHz** (Digilent Basys 3 dan Arty A7): $\text{CLKS\_PER\_BIT} = 100.000.000 / 115.200 = 868$ siklus clock (laju aktual 115.207,37 bps, galat $+0{,}006\%$).

Nilai galat $+0{,}006\%$ berada jauh di bawah batas toleransi UART standar ($\pm 2\%$). Untuk mencegah metastabilitas sinyal asinkron `uart_rx_i`, penerima UART dilengkapi *2-FF synchronizer* serta pencuplikan data tepat di titik tengah durasi bit (*mid-bit sampling*).

---

## 2.6 Kriptografi Ringan PRESENT-80 (ISO/IEC 29192-2)

**PRESENT-80** adalah *block cipher* ultra-ringan berbasis jaringan *Substitution-Permutation Network* (SPN) yang distandardisasi dalam **ISO/IEC 29192-2**. Cipher ini dirancang khusus untuk perangkat keras terbatas area dan daya dengan ukuran blok **64 bit**, panjang kunci **80 bit**, dan **31 ronde** diikuti satu operasi *post-whitening* pada ronde ke-32.

Setiap ronde $i \in \{1, \dots, 31\}$ menjalankan tiga transformasi utama terhadap register state 64-bit:

1. **`addRoundKey`:** Operasi XOR antara state 64-bit saat ini dengan *round key* $K_i$ (64 bit MSB dari register kunci 80-bit `key_q[79:16]`).
2. **`sBoxLayer`:** Substitusi non-linear paralel menggunakan 16 buah S-Box 4-bit identik sesuai Tabel 2.1.
3. **`pLayer`:** Permutasi posisi bit pada state 64-bit menggunakan pemetaan $P(b) = (16 \cdot b) \bmod 63$ untuk $0 \le b \le 62$ dan $P(63) = 63$.
4. **Key Schedule 80-bit:** Register kunci diputar ke kiri 61 bit (`{key_q[18:0], key_q[79:19]}`), 4 bit teratas `[79:76]` dilewatkan ke S-Box, dan bit `[19:15]` di-XOR dengan pencacah ronde 5-bit `rnd_q`.

**Tabel 2.1 — Tabel Substitusi 4-bit S-Box PRESENT (ISO/IEC 29192-2)**

| Input $x$ (Hex) | `0` | `1` | `2` | `3` | `4` | `5` | `6` | `7` | `8` | `9` | `A` | `B` | `C` | `D` | `E` | `F` |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Output $S[x]$ (Hex) | `C` | `5` | `6` | `B` | `9` | `0` | `A` | `D` | `3` | `E` | `F` | `8` | `4` | `7` | `1` | `2` |

---

## 2.7 Mode Operasi CTR, CBC-MAC, dan Proteksi *Replay*

Untuk menyediakan jaminan keamanan menyeluruh (*Authenticated Encryption* dengan proteksi *replay*) hanya bermodalkan **satu** mesin enkripsi `present80_engine` yang dipakai bergantian (*time-shared*), sistem menggabungkan tiga mekanisme berikut:

1. **Counter Mode (CTR — Kerahasiaan):**
   Blok counter 64-bit dibentuk dari gabungan *nonce* 32-bit dan konstanta counter 32-bit, yaitu $CTR = \{\text{nonce}_{32}, \text{32'h0000\_0001}\}$. *Keystream* dihasilkan lewat $KS = E_K(CTR)$, sehingga enkripsi dan dekripsi cukup menggunakan operasi XOR simetris ($C = P \oplus KS$ dan $P = C \oplus KS$) tanpa memerlukan perangkat keras dekripsi invers PRESENT-80.
2. **Cipher Block Chaining MAC (CBC-MAC — Integritas & Autentikasi):**
   Skema *Encrypt-then-MAC* menghitung tag autentikasi 32-bit dari dua blok 64-bit berantai:
   - Blok 1: $B_1 = \{\text{8'hA2}, \text{nonce}_{32}, \text{24'h000000}\}$, menghasilkan $S_1 = E_K(B_1)$.
   - Blok 2: $B_2 = S_1 \oplus C$, menghasilkan $S_2 = E_K(B_2)$.
   - Tag 32-bit diambil dari 32 bit MSB hasil enkripsi kedua: $\text{Tag} = S_2[63:32]$.
   Setiap manipulasi sekecil 1 bit pada *ciphertext*, *nonce*, atau tag akan mengubah hasil CBC-MAC secara drastis (*avalanche effect*) sehingga langsung ditolak dengan kode `ERR_AUTH (0xE1)`.
3. **Proteksi *Replay* Monotonik:**
   Sistem menyimpan register 32-bit `last_nonce` (bernilai `0` saat reset). Pada setiap paket dekripsi `0xA2` yang lolos verifikasi MAC, nilai *nonce* paket wajib memenuhi $\text{nonce} > \text{last\_nonce}$. Paket sah yang disadap dan dikirim ulang dengan *nonce* lama akan langsung ditolak dengan kode `ERR_REPLAY (0xE2)`.

---

## 2.8 Aliran RTL-to-GDSII Terbuka Menggunakan LibreLane

**LibreLane** (penerus OpenLane 2 yang dikelola oleh FOSSi Foundation) adalah kerangka kerja otomasi *open-source* untuk aliran implementasi fisik digital ASIC dari RTL hingga berkas GDSII. LibreLane mengorkestrasi rangkaian perangkat lunak EDA terbuka secara deterministik melalui lingkungan paket **Nix** maupun kontainer Docker:

- **Yosys:** Sintesis RTL Verilog/SystemVerilog menjadi *gate-level netlist* berbasiskan sel standar PDK dan menghasilkan statistik jumlah serta luas sel.
- **OpenROAD:** Menjalankan *floorplanning*, penempatan pin (`pin_order.cfg`), penempatan sel global dan detail, *Clock Tree Synthesis* (CTS), *global/detailed routing*, serta estimasi daya.
- **OpenSTA:** Melakukan analisis timing statis *pre-route* dan *post-route* untuk memverifikasi *setup/hold slack* dan menentukan frekuensi kerja maksimum ($F_{\max}$).
- **Magic, KLayout, dan Netgen:** Melakukan verifikasi *signoff* akhir berupa Magic DRC, KLayout DRC, KLayout XOR, dan Netgen LVS untuk memastikan layout `.gds` siap fabrikasi tanpa cacat.
