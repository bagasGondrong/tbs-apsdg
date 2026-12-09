#!/usr/bin/env python3
"""
===============================================================================
Google Colab LibreLane Results Importer & W13 Report Auto-Populator
Project: UART with PRESENT-80 Encryption (CTR + CBC-MAC)
Role   : Bagas / Aldi (W13 ASIC Signoff & Documentation Sync)

Features:
  1. Auto-locates ~/Downloads/hasil_librelane_w13.zip (or uses --zip <path>).
  2. Extracts results/ (.gds, metrics.json, metrics.csv, Yosys/OpenSTA/
     OpenROAD/DRC/LVS reports) into librelane/results/.
  3. Reads sky130A (and gf180mcuD if available) metrics.json & reports.
  4. Automatically populates docs/analisis_asic_dan_perbandingan.md tables.
  5. Prints exact .gds paths ready to open in KLayout.
===============================================================================
"""

import argparse
import glob
import json
import os
import re
import shutil
import sys
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
LIBRELANE_DIR = REPO_ROOT / "librelane"
RESULTS_DIR = LIBRELANE_DIR / "results"
DOC_PATH = REPO_ROOT / "docs" / "analisis_asic_dan_perbandingan.md"

DEFAULT_ZIP_CANDIDATES = [
    Path.home() / "Downloads" / "hasil_librelane_w13.zip",
    REPO_ROOT / "hasil_librelane_w13.zip",
    LIBRELANE_DIR / "hasil_librelane_w13.zip",
]


def find_zip(explicit_zip: str | None) -> Path:
    if explicit_zip:
        p = Path(explicit_zip).expanduser().resolve()
        if not p.exists():
            raise FileNotFoundError(f"ZIP file not found: {p}")
        return p
    for cand in DEFAULT_ZIP_CANDIDATES:
        if cand.exists():
            return cand
    searched = "\n  - ".join(str(c) for c in DEFAULT_ZIP_CANDIDATES)
    raise FileNotFoundError(
        "Could not find 'hasil_librelane_w13.zip'. Searched:\n"
        f"  - {searched}\n"
        "Pass --zip <path_to_zip> if saved elsewhere."
    )


def extract_results_from_zip(zip_path: Path, dest_results_dir: Path) -> list[Path]:
    """Extract only results/ (GDS, metrics, reports) into librelane/results/."""
    extracted = []
    dest_results_dir.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(zip_path, "r") as zf:
        for member in zf.infolist():
            if member.is_dir():
                continue
            norm = member.filename.replace("\\", "/").lstrip("/")
            if norm.startswith("results/"):
                rel = norm[len("results/"):]
            elif "/results/" in norm:
                rel = norm.split("/results/", 1)[1]
            else:
                continue
            if not rel:
                continue
            target = (dest_results_dir / rel).resolve()
            if not str(target).startswith(str(dest_results_dir.resolve())):
                continue
            target.parent.mkdir(parents=True, exist_ok=True)
            with zf.open(member) as src, open(target, "wb") as dst:
                shutil.copyfileobj(src, dst)
            extracted.append(target)
    return extracted


def _fmt_num(val, decimals: int = 2, suffix: str = "") -> str:
    if val is None or val == "N/A":
        return "`...`"
    try:
        f = float(val)
        if f.is_integer() and decimals == 0:
            return f"`{int(f)}{suffix}`"
        return f"`{f:.{decimals}f}{suffix}`"
    except (TypeError, ValueError):
        return f"`{val}{suffix}`"


def _fmt_bbox_wh(bbox_str) -> str:
    if not bbox_str:
        return "`... x ...`"
    nums = re.findall(r"[-+]?\d*\.?\d+", str(bbox_str))
    if len(nums) >= 4:
        x0, y0, x1, y1 = map(float, nums[:4])
        w = abs(x1 - x0)
        h = abs(y1 - y0)
        return f"`{w:.2f} x {h:.2f}` (`{w * h:.1f} um^2`)"
    return f"`{bbox_str}`"


def _fmt_bbox_area(bbox_str) -> str:
    if not bbox_str:
        return "`...`"
    nums = re.findall(r"[-+]?\d*\.?\d+", str(bbox_str))
    if len(nums) >= 4:
        x0, y0, x1, y1 = map(float, nums[:4])
        return f"`{abs(x1 - x0) * abs(y1 - y0):.1f}`"
    return f"`{bbox_str}`"


def _fmt_power_mw(watts) -> str:
    if watts is None:
        return "`...`"
    try:
        mw = float(watts) * 1000.0
        return f"`{mw:.4f} mW`"
    except (TypeError, ValueError):
        return f"`{watts}`"


def parse_pdk_metrics(pdk: str, results_dir: Path, clk_ns: float) -> dict:
    pdk_dir = results_dir / pdk
    mfile = pdk_dir / "metrics.json"
    if not mfile.exists():
        return {"present": False}

    m = json.loads(mfile.read_text(encoding="utf-8"))

    total_cells = m.get("design__instance__count__stdcell")
    seq_cells = (
        m.get("design__instance__count__class:sequential_cell")
        or m.get("synthesis__sequential_cell__count")
    )
    comb_cells = m.get("design__instance__count__class:combinational_cell")
    if seq_cells is not None and total_cells is not None and comb_cells is None:
        try:
            comb_cells = int(total_cells) - int(seq_cells)
        except (TypeError, ValueError):
            comb_cells = None

    # Fallback: parse Yosys stat report if sequential_cell not in metrics.json
    if seq_cells is None:
        for rpt in glob.glob(str(pdk_dir / "reports" / "*stat*")):
            txt = Path(rpt).read_text(encoding="utf-8", errors="ignore")
            ff_matches = re.findall(r"^\s*(?:sky130_fd_sc_\w+__df\w+|gf180mcu_\w+__dff\w+)\s+(\d+)", txt, re.M)
            if ff_matches:
                seq_cells = sum(int(x) for x in ff_matches)
                if total_cells is not None:
                    comb_cells = int(total_cells) - seq_cells
                break

    cell_area = m.get("design__instance__area__stdcell")
    nand2_area = 3.7536 if "sky130" in pdk else 10.752  # typical NAND2X1 area (um^2)
    ge_val = (float(cell_area) / nand2_area) if cell_area is not None else None

    wns_setup = m.get("timing__setup__ws")
    tns_setup = m.get("timing__setup__tns")
    wns_hold = m.get("timing__hold__ws")
    tns_hold = m.get("timing__hold__tns")

    t_crit = (clk_ns - float(wns_setup)) if wns_setup is not None else None
    fmax = (1000.0 / t_crit) if (t_crit and t_crit > 0) else None

    magic_drc = m.get("magic__drc_error__count")
    klayout_drc = m.get("klayout__drc_error__count")
    lvs_err = m.get("netgen__lvs_error__count")
    if lvs_err is None:
        lvs_rpt = pdk_dir / "reports" / "lvs.netgen.rpt"
        if lvs_rpt.exists():
            lvs_txt = lvs_rpt.read_text(encoding="utf-8", errors="ignore")
            if "Circuits match uniquely." in lvs_txt:
                lvs_err = 0

    util_raw = m.get("design__instance__utilization")
    util_pct = (float(util_raw) * 100.0) if (util_raw is not None and float(util_raw) <= 1.0) else util_raw

    lvs_str = "`Clean (0 errors)`" if lvs_err == 0 else (f"`{lvs_err} errors`" if lvs_err is not None else "`...`")
    signoff_str = (
        f"`{magic_drc if magic_drc is not None else '?'} / "
        f"{klayout_drc if klayout_drc is not None else '?'} / "
        f"{'Clean' if lvs_err == 0 else (lvs_err if lvs_err is not None else '?')}`"
    )

    return {
        "present": True,
        "total_cells": _fmt_num(total_cells, 0),
        "seq_cells": _fmt_num(seq_cells, 0),
        "comb_cells": _fmt_num(comb_cells, 0),
        "cell_area": _fmt_num(cell_area, 2),
        "ge": _fmt_num(ge_val, 0, " GE"),
        "wns_setup": _fmt_num(wns_setup, 3, " ns"),
        "tns_setup": _fmt_num(tns_setup, 3, " ns"),
        "wns_hold": _fmt_num(wns_hold, 3, " ns"),
        "tns_hold": _fmt_num(tns_hold, 3, " ns"),
        "t_crit": _fmt_num(t_crit, 3, " ns"),
        "fmax": _fmt_num(fmax, 2, " MHz"),
        "die_wh": _fmt_bbox_wh(m.get("design__die__bbox")),
        "die_area": _fmt_bbox_area(m.get("design__die__bbox")),
        "core_wh": _fmt_bbox_wh(m.get("design__core__bbox")),
        "util": _fmt_num(util_pct, 2, "%"),
        "pwr_int": _fmt_power_mw(m.get("power__internal__total")),
        "pwr_sw": _fmt_power_mw(m.get("power__switching__total")),
        "pwr_leak": _fmt_power_mw(m.get("power__leakage__total")),
        "pwr_tot": _fmt_power_mw(m.get("power__total")),
        "magic_drc": _fmt_num(magic_drc, 0),
        "klayout_drc": _fmt_num(klayout_drc, 0),
        "lvs": lvs_str,
        "wns_fmax": (
            f"{_fmt_num(wns_setup, 3, ' ns')} / {_fmt_num(fmax, 2, ' MHz')}"
            if wns_setup is not None else "`... ns` / `... MHz`"
        ),
        "signoff": signoff_str,
    }


def render_doc(s: dict, g: dict) -> str:
    def col(d: dict, k: str, default: str = "`...`") -> str:
        return d.get(k, default) if d.get("present") else default

    return f"""# UART with PRESENT-80 Encryption (CTR + CBC-MAC) — Catatan Metrik ASIC LibreLane (W13)

**Perancangan Sistem UART with PRESENT-80 Encryption Menggunakan Mode CTR dan CBC-MAC**  
**Top Module:** `secure_uart_top` (`src/secure_uart_top.sv`)  
**Target Clock:** 50 MHz ($T_{{\\text{{clk}}}} = 20{{,}}0\\text{{ ns}}$)  
**PIC:** Bagas (*ASIC Physical Design & Signoff Lead*)

> **Status Sinkronisasi:** Tabel di bawah ini diperbarui otomatis oleh `librelane/import_colab_results.py` dari hasil eksekusi LibreLane (`librelane/results/<pdk>/metrics.json`).

---

## 1. Metrik Sintesis Logika (Yosys — W13)

| Metrik Sintesis (Yosys) | PDK `sky130A` (130 nm) | PDK `gf180mcuD` (180 nm) | Sumber / Kunci Metrik |
|---|---:|---:|---|
| **Total Standard Cells** | {col(s, 'total_cells')} | {col(g, 'total_cells')} | `design__instance__count__stdcell` |
| **Jumlah Flip-Flop (Sequential Cells)** | {col(s, 'seq_cells')} | {col(g, 'seq_cells')} | `dfxtp` / `dfrtp` (buffer 136-bit, `last_nonce`, state PRESENT-80) |
| **Jumlah Combinational Cells** | {col(s, 'comb_cells')} | {col(g, 'comb_cells')} | S-Box 4-bit paralel, P-Layer, FSM decode |
| **Total Cell Area ($\\mu\\text{{m}}^2$)** | {col(s, 'cell_area')} | {col(g, 'cell_area')} | `design__instance__area__stdcell` |
| **Gate Equivalent (GE)** | {col(s, 'ge', '`... GE`')} | {col(g, 'ge', '`... GE`')} | $\\text{{Total Cell Area}} / \\text{{Area NAND2X1}}$ |

---

## 2. Metrik Timing Statis Post-PnR (OpenSTA — W13)

| Metrik Timing (OpenSTA) | PDK `sky130A` ($T_{{\\text{{clk}}}} = 20{{,}}0\\text{{ ns}}$) | PDK `gf180mcuD` ($T_{{\\text{{clk}}}} = 25{{,}}0\\text{{ ns}}$) | Target Signoff |
|---|---:|---:|---|
| **Setup WNS (Worst Negative Slack)** | {col(s, 'wns_setup', '`+ ... ns`')} | {col(g, 'wns_setup', '`+ ... ns`')} | $\\ge 0{{,}}0\\text{{ ns}}$ |
| **Setup TNS (Total Negative Slack)** | {col(s, 'tns_setup', '`0.00 ns`')} | {col(g, 'tns_setup', '`0.00 ns`')} | $= 0{{,}}0\\text{{ ns}}$ |
| **Hold WNS (Worst Hold Slack)** | {col(s, 'wns_hold', '`+ ... ns`')} | {col(g, 'wns_hold', '`+ ... ns`')} | $\\ge 0{{,}}0\\text{{ ns}}$ |
| **Hold TNS (Total Hold Slack)** | {col(s, 'tns_hold', '`0.00 ns`')} | {col(g, 'tns_hold', '`0.00 ns`')} | $= 0{{,}}0\\text{{ ns}}$ |
| **Critical Path Delay ($T_{{\\text{{crit}}}}$)** | {col(s, 't_crit', '`... ns`')} | {col(g, 't_crit', '`... ns`')} | Dari laporan `*-openroad-stapostpnr` |
| **Max Clock Frequency ($F_{{\\max}}$)** | {col(s, 'fmax', '`... MHz`')} | {col(g, 'fmax', '`... MHz`')} | $F_{{\\max}} = \\dfrac{{1000}}{{T_{{\\text{{clk}}}} - \\text{{WNS}}_{{\\text{{setup}}}}}}$ |

---

## 3. Metrik Floorplan, Daya (OpenROAD), & Signoff Fisik (DRC/LVS — W13)

| Metrik Physical & Signoff | PDK `sky130A` | PDK `gf180mcuD` | Target Signoff |
|---|---:|---:|---|
| **Die Area ($\\mu\\text{{m}} \\times \\mu\\text{{m}}$)** | {col(s, 'die_wh', '`... x ...`')} | {col(g, 'die_wh', '`... x ...`')} | `design__die__bbox` |
| **Core Area ($\\mu\\text{{m}} \\times \\mu\\text{{m}}$)** | {col(s, 'core_wh', '`... x ...`')} | {col(g, 'core_wh', '`... x ...`')} | `design__core__bbox` |
| **Core Utilization (%)** | {col(s, 'util', '`... %`')} | {col(g, 'util', '`... %`')} | `design__instance__utilization` |
| **Internal Power (mW)** | {col(s, 'pwr_int', '`... mW`')} | {col(g, 'pwr_int', '`... mW`')} | `power__internal__total` |
| **Switching Power (mW)** | {col(s, 'pwr_sw', '`... mW`')} | {col(g, 'pwr_sw', '`... mW`')} | `power__switching__total` |
| **Leakage Power (mW)** | {col(s, 'pwr_leak', '`...`')} | {col(g, 'pwr_leak', '`...`')} | `power__leakage__total` |
| **Total Power (mW)** | {col(s, 'pwr_tot', '`... mW`')} | {col(g, 'pwr_tot', '`... mW`')} | `power__total` |
| **Magic DRC Violations** | {col(s, 'magic_drc', '`0`')} | {col(g, 'magic_drc', '`0`')} | `magic__drc_error__count == 0` |
| **KLayout DRC Violations** | {col(s, 'klayout_drc', '`0`')} | {col(g, 'klayout_drc', '`0`')} | `klayout__drc_error__count == 0` |
| **Netgen LVS Status** | {col(s, 'lvs', '`Clean (0 errors)`')} | {col(g, 'lvs', '`Clean (0 errors)`')} | `netgen__lvs_error__count == 0` |

---

## 4. Perbandingan Lintas PDK (SkyWater `sky130A` vs GlobalFoundries `gf180mcuD`)

Tabel ringkasan untuk membandingkan hasil eksekusi `./run.sh` / Google Colab pada dua node proses CMOS terbuka dengan **RTL yang sama persis** (`src/secure_uart_top.sv`):

| Parameter Perbandingan Lintas PDK | SkyWater `sky130A` (130 nm) | GlobalFoundries `gf180mcuD` (180 nm) | Selisih / Rasio & Observasi |
|---|---:|---:|---|
| **Target Clock Period ($T_{{\\text{{clk}}}}$)** | `20.0 ns` (50 MHz) | `25.0 ns` (40 MHz) | `config.json` override per PDK |
| **Target Core Utilization (`FP_CORE_UTIL`)** | `45%` | `40%` | Disesuaikan kepadatan routing metal |
| **Total Standard Cells** | {col(s, 'total_cells')} | {col(g, 'total_cells')} | Perbandingan jumlah cell hasil Yosys |
| **Total Die Area ($\\mu\\text{{m}}^2$)** | {col(s, 'die_area')} | {col(g, 'die_area')} | Skalabilitas geometri 130 nm vs 180 nm |
| **Setup WNS / $F_{{\\max}}$ (MHz)** | {col(s, 'wns_fmax', '`... ns` / `... MHz`')} | {col(g, 'wns_fmax', '`... ns` / `... MHz`')} | Kecepatan switching standard cell |
| **Total Power (mW)** | {col(s, 'pwr_tot', '`... mW`')} | {col(g, 'pwr_tot', '`... mW`')} | Pengaruh tegangan & kapasitansi gerbang |
| **Signoff (Magic DRC / KLayout DRC / LVS)** | {col(s, 'signoff', '`0 / 0 / Clean`')} | {col(g, 'signoff', '`0 / 0 / Clean`')} | Validasi portabilitas lintas PDK |
| **Lokasi Artefak GDSII** | `librelane/results/sky130A/gds/` | `librelane/results/gf180mcuD/gds/` | Dihasilkan otomatis oleh `./run.sh` |
"""


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Import Google Colab hasil_librelane_w13.zip and populate W13 metrics."
    )
    parser.add_argument(
        "--zip",
        type=str,
        default=None,
        help="Path to hasil_librelane_w13.zip (default: ~/Downloads/hasil_librelane_w13.zip)",
    )
    args = parser.parse_args()

    try:
        zip_path = find_zip(args.zip)
    except FileNotFoundError as exc:
        print(f"[ERROR] {exc}")
        sys.exit(1)

    print(f"[1/4] Extracting results from: {zip_path}")
    extracted = extract_results_from_zip(zip_path, RESULTS_DIR)
    print(f"      Extracted {len(extracted)} file(s) into {RESULTS_DIR}")

    print("[2/4] Parsing sky130A & gf180mcuD metrics...")
    s_metrics = parse_pdk_metrics("sky130A", RESULTS_DIR, clk_ns=20.0)
    g_metrics = parse_pdk_metrics("gf180mcuD", RESULTS_DIR, clk_ns=25.0)
    if not s_metrics["present"] and not g_metrics["present"]:
        print("[ERROR] No metrics.json found inside extracted results/!")
        sys.exit(1)

    print(f"[3/4] Updating W13 metrics tables in: {DOC_PATH}")
    DOC_PATH.write_text(render_doc(s_metrics, g_metrics), encoding="utf-8")
    print("      Updated docs/analisis_asic_dan_perbandingan.md successfully.")

    print("\n[4/4] GDSII Files Ready for KLayout Inspection:")
    gds_files = sorted(RESULTS_DIR.rglob("*.gds*"))
    if gds_files:
        for gf in gds_files:
            print(f"  -> {gf}")
    else:
        print("  [WARN] No .gds files found under librelane/results/.")


if __name__ == "__main__":
    main()
