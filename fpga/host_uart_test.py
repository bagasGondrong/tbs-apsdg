#!/usr/bin/env python3
"""
===============================================================================
Real-Time Host PC <-> FPGA Hardware Verification Script (USB-UART)
Synchronized 100% with src/secure_uart_top.sv & tb/golden_model.py
  - Frame Format : 17-byte TX (Host -> FPGA) / 17-byte RX (FPGA -> Host)
  - Default Key  : 0x0123456789ABCDEF0123 (PRESENT-80, ISO/IEC 29192-2)
  - Baud Rate    : 115200 bps, 8N1

Usage Examples:
  python fpga/host_uart_test.py --port COM3 --baud 115200
  python fpga/host_uart_test.py --port /dev/ttyUSB1 --baud 115200
  python fpga/host_uart_test.py --list-ports
  python fpga/host_uart_test.py --self-test

Course: Aplikasi Sistem Digital (ACK3DAB3) - Deliverable W12
Author: Aldi (Verification & FPGA Integration Lead)
===============================================================================
"""

import argparse
import os
import sys
import time

# Import shared Golden Model from tb/golden_model.py
REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO_ROOT, "tb"))

from golden_model import (  # noqa: E402
    DEFAULT_KEY_80,
    RSP_ACK,
    RSP_ENC_OK,
    RSP_ERR_AUTH,
    RSP_ERR_HDR,
    RSP_ERR_REPLAY,
    SecureUARTDeviceModel,
    generate_scenarios,
    self_check_iso_vectors,
)

FRAME_BYTES = 17

RSP_LABELS = {
    RSP_ENC_OK:     "0xA2 (ENC_OK)",
    RSP_ACK:        "0xC1 (ACK)",
    RSP_ERR_AUTH:   "0xE1 (ERR_AUTH)",
    RSP_ERR_REPLAY: "0xE2 (ERR_REPLAY)",
    RSP_ERR_HDR:    "0xE3 (ERR_HDR)",
}


def format_hex(data: bytes | list[int]) -> str:
    return " ".join(f"{b:02X}" for b in data)


def list_serial_ports() -> None:
    try:
        import serial.tools.list_ports
    except ImportError:
        print("[ERROR] pyserial is not installed. Install with: pip install pyserial")
        sys.exit(1)

    ports = list(serial.tools.list_ports.comports())
    if not ports:
        print("No active serial COM/tty ports detected.")
        return
    print("Available Serial Ports:")
    for p in ports:
        print(f"  - {p.device:<12} : {p.description} [{p.hwid}]")


class LoopbackGoldenTransport:
    """In-memory loopback transport against Golden Model for --self-test mode."""

    def __init__(self) -> None:
        self.model = SecureUARTDeviceModel(DEFAULT_KEY_80)

    def reset_input_buffer(self) -> None:
        pass

    def reset_output_buffer(self) -> None:
        pass

    def exchange(self, tx_frame: bytes) -> tuple[bytes, float]:
        t0 = time.perf_counter()
        rx_list = self.model.process_frame(list(tx_frame))
        dt_ms = (time.perf_counter() - t0) * 1000.0
        return bytes(rx_list), dt_ms

    def close(self) -> None:
        pass


class PySerialTransport:
    """Physical USB-UART serial transport to FPGA board via pyserial."""

    def __init__(self, port: str, baud: int, timeout: float) -> None:
        try:
            import serial
        except ImportError:
            print("[ERROR] pyserial is not installed. Run: pip install pyserial")
            sys.exit(1)

        try:
            self.ser = serial.Serial(
                port=port,
                baudrate=baud,
                bytesize=serial.EIGHTBITS,
                parity=serial.PARITY_NONE,
                stopbits=serial.STOPBITS_ONE,
                timeout=timeout,
                write_timeout=timeout,
            )
        except Exception as exc:
            print(f"[ERROR] Failed to open serial port '{port}' @ {baud} bps: {exc}")
            sys.exit(1)

        # Allow FTDI / USB-TTL bridge settle time without toggling DTR reset
        time.sleep(0.15)
        self.ser.reset_input_buffer()
        self.ser.reset_output_buffer()

    def exchange(self, tx_frame: bytes) -> tuple[bytes, float]:
        t0 = time.perf_counter()
        self.ser.write(tx_frame)
        self.ser.flush()
        rx_frame = self.ser.read(FRAME_BYTES)
        dt_ms = (time.perf_counter() - t0) * 1000.0
        return rx_frame, dt_ms

    def close(self) -> None:
        if self.ser and self.ser.is_open:
            self.ser.close()


def run_hardware_verification(transport, port_label: str, baud: int, delay_ms: int) -> int:
    print("\n" + "=" * 78)
    print("  SECURE UART (PRESENT-80 CTR + CBC-MAC) - W12 FPGA HARDWARE VERIFICATION")
    print(f"  Target Port : {port_label} | Baud Rate : {baud} bps (8N1)")
    print(f"  Key (80-bit): 0x{DEFAULT_KEY_80:020X}")
    print("=" * 78)

    if not self_check_iso_vectors():
        return 1

    scenarios = generate_scenarios(DEFAULT_KEY_80)
    results = []
    replay_hint_needed = False

    print("\n" + "=" * 78)
    print("2. EXECUTING 4 LIVE UART SECURITY SCENARIOS (17B TX -> 17B RX)")
    print("=" * 78)

    for idx, sc in enumerate(scenarios, 1):
        tx_bytes = bytes(sc["input_bytes"])
        exp_bytes = bytes(sc["output_bytes"])

        print(f"\n--- [{idx}/4] {sc['name']} ---")
        print(f"  TX -> FPGA (17B) : {format_hex(tx_bytes)}")

        rx_bytes, latency_ms = transport.exchange(tx_bytes)

        if len(rx_bytes) != FRAME_BYTES:
            print(f"  RX <- FPGA ({len(rx_bytes):2d}B) : {format_hex(rx_bytes)} [TIMEOUT / INCOMPLETE]")
            passed = False
            act_code_str = f"TIMEOUT ({len(rx_bytes)}/17B)"
        else:
            print(f"  RX <- FPGA (17B) : {format_hex(rx_bytes)}")
            print(f"  Expected   (17B) : {format_hex(exp_bytes)}")
            passed = rx_bytes == exp_bytes
            act_code = rx_bytes[0]
            act_code_str = RSP_LABELS.get(act_code, f"0x{act_code:02X}")

            rx_nonce = int.from_bytes(rx_bytes[1:5], "big")
            rx_data = int.from_bytes(rx_bytes[5:13], "big")
            rx_tag = int.from_bytes(rx_bytes[13:17], "big")
            print(
                f"  Decoded Response : Status={act_code_str}, Nonce=0x{rx_nonce:08X}, "
                f"Data=0x{rx_data:016X}, Tag=0x{rx_tag:08X}"
            )

            if idx == 2 and not passed and act_code == RSP_ERR_REPLAY:
                replay_hint_needed = True

        exp_code_str = RSP_LABELS.get(exp_bytes[0], f"0x{exp_bytes[0]:02X}")
        verdict = "PASS" if passed else "FAIL"
        print(f"  Round-Trip Time  : {latency_ms:.3f} ms  -->  [{verdict}]")

        results.append({
            "idx": idx,
            "name": sc["name"].replace(f"Scenario {idx}: ", ""),
            "exp_status": exp_code_str,
            "act_status": act_code_str,
            "latency_ms": latency_ms,
            "verdict": verdict,
        })

        if delay_ms > 0 and idx < len(scenarios):
            time.sleep(delay_ms / 1000.0)

    # Summary Table for W12 Report (Bab VI)
    pass_cnt = sum(1 for r in results if r["verdict"] == "PASS")
    fail_cnt = len(results) - pass_cnt

    print("\n" + "=" * 92)
    print("  W12 HARDWARE VERIFICATION SUMMARY TABLE (FOR BAB VI DOCUMENTATION)")
    print("=" * 92)
    print(f"  {'#':<3} {'Scenario':<35} {'Expected':<18} {'Actual':<18} {'Latency':>9} {'Result':>7}")
    print("  " + "-" * 88)
    for r in results:
        print(
            f"  {r['idx']:<3} {r['name'][:35]:<35} {r['exp_status']:<18} "
            f"{r['act_status']:<18} {r['latency_ms']:>7.3f}ms {'[' + r['verdict'] + ']':>7}"
        )
    print("  " + "-" * 88)
    print(f"  TOTAL: {len(results)} Scenarios | PASSED: {pass_cnt} | FAILED: {fail_cnt}")
    print("=" * 92)

    if replay_hint_needed:
        print(
            "\n  [TIP] Scenario 2 returned 0xE2 (ERR_REPLAY) because the FPGA's hardware "
            "last_nonce register\n        already held Nonce >= 2 from a previous run. "
            "Press the physical reset button (btn_rst_i)\n        on the FPGA board to clear "
            "last_nonce back to 0, then run this script again!"
        )

    return 0 if fail_cnt == 0 else 1


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Real-Time PC-to-FPGA UART Verification for PRESENT-80 (CTR + CBC-MAC)"
    )
    parser.add_argument("--port", type=str, help="Serial port (e.g. COM3 or /dev/ttyUSB1)")
    parser.add_argument("--baud", type=int, default=115200, help="UART baud rate (default: 115200)")
    parser.add_argument("--timeout", type=float, default=2.0, help="Read timeout in seconds (default: 2.0)")
    parser.add_argument(
        "--delay-ms",
        type=int,
        default=450,
        help="Inter-scenario pause in ms so 400 ms LED blinks are distinct (default: 450)",
    )
    parser.add_argument("--list-ports", action="store_true", help="List available serial ports and exit")
    parser.add_argument(
        "--self-test",
        action="store_true",
        help="Run end-to-end protocol verification against local Golden Model loopback",
    )

    args = parser.parse_args()

    if args.list_ports:
        list_serial_ports()
        sys.exit(0)

    if args.self_test:
        transport = LoopbackGoldenTransport()
        try:
            rc = run_hardware_verification(transport, "GOLDEN-LOOPBACK", args.baud, delay_ms=0)
        finally:
            transport.close()
        sys.exit(rc)

    if not args.port:
        parser.print_help()
        print("\n[ERROR] Please specify --port COMx (or use --list-ports / --self-test).")
        sys.exit(1)

    transport = PySerialTransport(args.port, args.baud, args.timeout)
    try:
        rc = run_hardware_verification(transport, args.port, args.baud, args.delay_ms)
    finally:
        transport.close()
    sys.exit(rc)


if __name__ == "__main__":
    main()
