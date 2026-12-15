# PERNYATAAN PENGGUNAAN AI (*AI-USE STATEMENT*)

**Mata Kuliah:** Aplikasi Sistem Digital (ACK3DAB3) — S1 Teknik Komputer, Telkom University  
**Judul Proyek:** UART with PRESENT-80 Encryption (CTR + CBC-MAC)  
**Subjudul Laporan:** Perancangan Sistem UART with PRESENT-80 Encryption Menggunakan Mode CTR dan CBC-MAC  
**Anggota Tim:** Alwi (Anggota 1), Aldi (Anggota 2), Bagas (Anggota 3)

---

## 1. Deklarasi Transparansi

Sesuai ketentuan dokumen tugas besar ACK3DAB3 (*Project Requirements — Documentation*), tim menyatakan secara transparan bahwa perangkat bantu berbasis kecerdasan artifisial (*AI coding & documentation assistant*) digunakan secara terbatas sebagai asisten produktivitas selama pengerjaan proyek ini. Seluruh keputusan arsitektur, verifikasi fungsional, pengujian perangkat keras, analisis hasil simulasi/sintesis, dan validasi akhir sepenuhnya ditinjau, diuji, dan dipertanggungjawabkan oleh anggota tim.

## 2. Rincian Ruang Lingkup Penggunaan AI

| Tahap / Artefak | Peran Asisten AI | Verifikasi & Validasi Mandiri oleh Tim |
|---|---|---|
| **Perencanaan & Spesifikasi (W11)** | Membantu menyusun format paket UART 17-byte, skema pembagian tugas 3 anggota, dan daftar cek rubrik. | Disepakati dan dikunci bersama antar-anggota tim berdasarkan standar ISO/IEC 29192-2 dan kebutuhan demo. |
| **Verifikasi & Testbench (`tb/`)** | Membantu penyusunan *boilerplate* `golden_model.py`, skrip otomasi `run_sim.ps1`/`run_sim.sh`, dan tambahan skenario uji *timeout*/reset pada `tb_secure_uart.sv`. | Divalidasi langsung terhadap 4 vektor uji resmi ISO/IEC 29192-2 Appendix I, lulus `verilator --lint-only -Wall` (0 warning), dan lulus 7/7 skenario simulasi Icarus Verilog (`tb/sim_log.txt` & `tb/wave.vcd`). |
| **Wrapper & Constraints FPGA (`fpga/`)** | Membantu penyusunan `fpga_wrapper.sv` (*debouncer*, *pulse stretcher*, *heartbeat*), *pin constraints* multi-board (`basys3.xdc`, `arty_a7.xdc`, `de10_lite.qsf`), dan `host_uart_test.py`. | Setiap pin diperiksa silang terhadap *master XDC* Digilent & manual Terasic DE10-Lite; wrapper lulus `verilator --lint-only -Wall` serta uji fungsional *loopback* `host_uart_test.py --self-test`. |
| **Otomasi ASIC LibreLane (`librelane/`)** | Membantu pembuatan notebook eksekusi Google Colab (`run_librelane_colab.ipynb`) dan skrip pengimpor metrik (`import_colab_results.py`). | Seluruh angka metrik ASIC (`5711` sel, `Fmax = 57,59 MHz`, `3,30 mW`, Magic/KLayout DRC = `0`, Netgen LVS = `Circuits match uniquely`) berasal langsung dari eksekusi nyata LibreLane 3.0.17 pada PDK `sky130A`, bukan angka fabrikasi. |
| **Dokumentasi (`README.md`, `docs/`)** | Membantu penyusunan struktur teks draf dokumentasi dan pemformatan tabel Markdown. | Seluruh isi, rumus, nomor pin, dan data hasil diperiksa ulang terhadap kode aktual dan log keluaran alat EDA. |

## 3. Pernyataan Tanggung Jawab

Setiap anggota tim memahami secara penuh rancangan, alur kerja, dan kode pada bagian masing-masing serta siap menjelaskan dan mendemonstrasikannya secara langsung pada sesi presentasi W14–W16.
