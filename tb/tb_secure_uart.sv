// =============================================================================
// Module: tb_secure_uart
// Self-checking testbench for secure_uart_top (updated to match RTL ports/frames)
//  - 50 MHz clock, 115200 baud, 8N1
//  - Input frame 17 B, output frame 17 B, 34 B per scenario in tb/test_vectors.hex
//  - Scenarios: 1) Encrypt+MAC  2) Decrypt+Verify (ACK 0xC1)
//               3) Tampering (ERR_AUTH 0xE1)  4) Replay (ERR_REPLAY 0xE2)
//               5) Unknown Header (ERR_HDR 0xE3)
//               6) Inter-Byte Timeout Recovery in S_RX
//               7) Active-Low Reset (rst_n) State & Nonce Clearing
// Run from repo root (paths are tb/test_vectors.hex and tb/wave.vcd).
// Author: Aldi (Verification & FPGA Integration Lead), updated for RTL v2
// =============================================================================

`timescale 1ns / 1ps

module tb_secure_uart;

    localparam int CLK_FREQ     = 50_000_000;
    localparam int BAUD_RATE    = 115_200;
    localparam real CLK_PERIOD  = 20.0;
    localparam int CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam int FRAME_LEN    = 17;
    localparam int SCEN_LEN     = 34;

    logic clk;
    logic rst_n;
    logic rx;
    logic tx;
    logic status_ack;
    logic status_err_auth;
    logic status_err_replay;
    logic status_err_hdr;
    logic dut_busy;

    logic [7:0] test_mem [0:135];

    int pass_count = 0;
    int fail_count = 0;

    secure_uart_top #(
        .CLK_HZ(CLK_FREQ),
        .BAUD(BAUD_RATE),
        .KEY(80'h0123456789ABCDEF0123)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .uart_rx_i(rx),
        .uart_tx_o(tx),
        .led_ack(status_ack),
        .led_err_auth(status_err_auth),
        .led_err_replay(status_err_replay),
        .led_err_hdr(status_err_hdr),
        .busy_o(dut_busy)
    );

    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD / 2.0) clk = ~clk;
    end

    task uart_send_byte(input logic [7:0] data);
        int bit_idx;
        begin
            rx = 1'b0;
            repeat (CLKS_PER_BIT) @(posedge clk);
            for (bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin
                rx = data[bit_idx];
                repeat (CLKS_PER_BIT) @(posedge clk);
            end
            rx = 1'b1;
            repeat (CLKS_PER_BIT) @(posedge clk);
        end
    endtask

    task uart_recv_byte(output logic [7:0] data, input int timeout_clks = 500_000);
        int count;
        int bit_idx;
        begin
            count = 0;
            while (tx !== 1'b0) begin
                @(posedge clk);
                count = count + 1;
                if (count > timeout_clks) begin
                    $display("    [ERROR] Timeout waiting for UART start bit on tx line!");
                    data = 8'hFF;
                    return;
                end
            end
            repeat (CLKS_PER_BIT / 2) @(posedge clk);
            for (bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin
                repeat (CLKS_PER_BIT) @(posedge clk);
                data[bit_idx] = tx;
            end
            repeat (CLKS_PER_BIT) @(posedge clk);
            repeat (CLKS_PER_BIT / 2) @(posedge clk);
        end
    endtask

    task run_scenario(
        input int scenario_num,
        input string scenario_title,
        input int base_offset
    );
        logic [7:0] in_frame  [0:FRAME_LEN-1];
        logic [7:0] exp_frame [0:FRAME_LEN-1];
        logic [7:0] act_frame [0:FRAME_LEN-1];
        bit scenario_ok;
        logic exp_ack, exp_auth, exp_rep;
        int i;
        begin
            scenario_ok = 1'b1;
            $display("----------------------------------------------------------------------");
            $display("Running Scenario %0d: %s", scenario_num, scenario_title);
            $display("----------------------------------------------------------------------");

            for (i = 0; i < FRAME_LEN; i = i + 1) begin
                in_frame[i]  = test_mem[base_offset + i];
                exp_frame[i] = test_mem[base_offset + FRAME_LEN + i];
            end

            $write("  Transmitting Input Frame (17B): ");
            for (i = 0; i < FRAME_LEN; i = i + 1) $write("%02X ", in_frame[i]);
            $write("\n");

            for (i = 0; i < FRAME_LEN; i = i + 1) uart_send_byte(in_frame[i]);

            $display("  Receiving 17-Byte Response from DUT...");
            for (i = 0; i < FRAME_LEN; i = i + 1) uart_recv_byte(act_frame[i]);

            $write("  Expected Output (17B)         : ");
            for (i = 0; i < FRAME_LEN; i = i + 1) $write("%02X ", exp_frame[i]);
            $write("\n");
            $write("  Actual Output   (17B)         : ");
            for (i = 0; i < FRAME_LEN; i = i + 1) $write("%02X ", act_frame[i]);
            $write("\n");

            for (i = 0; i < FRAME_LEN; i = i + 1) begin
                if (act_frame[i] !== exp_frame[i]) begin
                    $display("  [MISMATCH] Byte %0d: Expected=0x%02X, Actual=0x%02X",
                             i, exp_frame[i], act_frame[i]);
                    scenario_ok = 1'b0;
                end
            end

            // LED flags: A1 response (0xA2) lights nothing; C1 -> ack; E1 -> auth; E2 -> replay
            exp_ack  = (exp_frame[0] == 8'hC1);
            exp_auth = (exp_frame[0] == 8'hE1);
            exp_rep  = (exp_frame[0] == 8'hE2);
            if (status_ack !== exp_ack || status_err_auth !== exp_auth ||
                status_err_replay !== exp_rep || status_err_hdr !== 1'b0) begin
                $display("  [MISMATCH] Status flags: ack=%b err_auth=%b err_replay=%b err_hdr=%b",
                         status_ack, status_err_auth, status_err_replay, status_err_hdr);
                scenario_ok = 1'b0;
            end

            if (scenario_ok) begin
                $display("  >> [PASS] Scenario %0d: %s", scenario_num, scenario_title);
                pass_count = pass_count + 1;
            end else begin
                $display("  >> [FAIL] Scenario %0d: %s", scenario_num, scenario_title);
                fail_count = fail_count + 1;
            end

            repeat (2000) @(posedge clk);
        end
    endtask

    initial begin
        $dumpfile("tb/wave.vcd");
        $dumpvars(0, tb_secure_uart);

        $display("\n======================================================================");
        $display("   STARTING SECURE UART VERIFICATION");
        $display("   Clock: %0d MHz, Baud Rate: %0d, Clks/Bit: %0d",
                 CLK_FREQ / 1_000_000, BAUD_RATE, CLKS_PER_BIT);
        $display("======================================================================");

        $readmemh("tb/test_vectors.hex", test_mem);

        rx    = 1'b1;
        rst_n = 1'b0;
        repeat (50) @(posedge clk);
        rst_n = 1'b1;
        repeat (100) @(posedge clk);

        run_scenario(1, "Normal Encrypt + MAC (Expects A2 response)",        0);
        run_scenario(2, "Normal Decrypt + Verify (Expects ACK 0xC1)",        SCEN_LEN);
        run_scenario(3, "Tampering, 1 bit CT flipped (Expects ERR_AUTH 0xE1)", 2*SCEN_LEN);
        run_scenario(4, "Replay, old nonce (Expects ERR_REPLAY 0xE2)",       3*SCEN_LEN);

        // -----------------------------------------------------------------
        // Scenario 5: Unknown Header (0xFF -> ERR_HDR 0xE3, led_err_hdr=1)
        // -----------------------------------------------------------------
        begin
            logic [7:0] hdr_rx [0:FRAME_LEN-1];
            bit sc5_ok;
            int j;
            sc5_ok = 1'b1;
            $display("----------------------------------------------------------------------");
            $display("Running Scenario 5: Unknown Header 0xFF (Expects ERR_HDR 0xE3)");
            $display("----------------------------------------------------------------------");
            uart_send_byte(8'hFF);
            for (j = 1; j < FRAME_LEN; j = j + 1) uart_send_byte(8'h00);
            for (j = 0; j < FRAME_LEN; j = j + 1) uart_recv_byte(hdr_rx[j]);
            if (hdr_rx[0] !== 8'hE3) sc5_ok = 1'b0;
            for (j = 1; j < FRAME_LEN; j = j + 1) begin
                if (hdr_rx[j] !== 8'h00) sc5_ok = 1'b0;
            end
            if (status_err_hdr !== 1'b1 || status_ack !== 1'b0 ||
                status_err_auth !== 1'b0 || status_err_replay !== 1'b0) begin
                $display("  [MISMATCH] Status flags: ack=%b auth=%b replay=%b hdr=%b",
                         status_ack, status_err_auth, status_err_replay, status_err_hdr);
                sc5_ok = 1'b0;
            end
            if (sc5_ok) begin
                $display("  >> [PASS] Scenario 5: Unknown Header 0xFF -> ERR_HDR (0xE3)");
                pass_count = pass_count + 1;
            end else begin
                $display("  >> [FAIL] Scenario 5: Unknown Header 0xFF");
                fail_count = fail_count + 1;
            end
            repeat (2000) @(posedge clk);
        end

        // -----------------------------------------------------------------
        // Scenario 6: Inter-Byte Timeout Recovery in S_RX
        // -----------------------------------------------------------------
        begin
            logic [7:0] to_rx [0:FRAME_LEN-1];
            bit sc6_ok;
            int j;
            sc6_ok = 1'b1;
            $display("----------------------------------------------------------------------");
            $display("Running Scenario 6: Inter-Byte Timeout Recovery (Partial Frame Drop)");
            $display("----------------------------------------------------------------------");
            // Send only 3 bytes of a partial frame, then stall > TIMEOUT_CLKS (20*CLKS_PER_BIT)
            uart_send_byte(8'hA1);
            uart_send_byte(8'h00);
            uart_send_byte(8'h00);
            repeat (CLKS_PER_BIT * 22) @(posedge clk);
            if (dut_busy !== 1'b0) begin
                $display("  [MISMATCH] DUT remained busy after inter-byte timeout!");
                sc6_ok = 1'b0;
            end
            // Send full Scenario 1 frame immediately after timeout; must succeed cleanly
            for (j = 0; j < FRAME_LEN; j = j + 1) uart_send_byte(test_mem[j]);
            for (j = 0; j < FRAME_LEN; j = j + 1) uart_recv_byte(to_rx[j]);
            for (j = 0; j < FRAME_LEN; j = j + 1) begin
                if (to_rx[j] !== test_mem[FRAME_LEN + j]) sc6_ok = 1'b0;
            end
            if (sc6_ok) begin
                $display("  >> [PASS] Scenario 6: Partial frame dropped & recovered cleanly");
                pass_count = pass_count + 1;
            end else begin
                $display("  >> [FAIL] Scenario 6: Inter-Byte Timeout Recovery");
                fail_count = fail_count + 1;
            end
            repeat (2000) @(posedge clk);
        end

        // -----------------------------------------------------------------
        // Scenario 7: Active-Low Reset (rst_n) Clears LEDs & Replay Nonce
        // -----------------------------------------------------------------
        begin
            logic [7:0] rst_rx [0:FRAME_LEN-1];
            bit sc7_ok;
            int j;
            sc7_ok = 1'b1;
            $display("----------------------------------------------------------------------");
            $display("Running Scenario 7: Active-Low Reset (rst_n) & Nonce Reset Check");
            $display("----------------------------------------------------------------------");
            rst_n = 1'b0;
            repeat (20) @(posedge clk);
            if (status_ack !== 1'b0 || status_err_auth !== 1'b0 ||
                status_err_replay !== 1'b0 || status_err_hdr !== 1'b0 || dut_busy !== 1'b0) begin
                $display("  [MISMATCH] Outputs not cleared during rst_n=0!");
                sc7_ok = 1'b0;
            end
            rst_n = 1'b1;
            repeat (100) @(posedge clk);
            // Send Nonce=1 decrypt packet (from Scenario 4) -> must now ACK (0xC1) since last_nonce=0
            for (j = 0; j < FRAME_LEN; j = j + 1) uart_send_byte(test_mem[3*SCEN_LEN + j]);
            for (j = 0; j < FRAME_LEN; j = j + 1) uart_recv_byte(rst_rx[j]);
            if (rst_rx[0] !== 8'hC1 || status_ack !== 1'b1) begin
                $display("  [MISMATCH] Expected ACK 0xC1 after reset, got 0x%02X (ack=%b)",
                         rst_rx[0], status_ack);
                sc7_ok = 1'b0;
            end
            if (sc7_ok) begin
                $display("  >> [PASS] Scenario 7: Active-Low Reset cleared state & replay nonce");
                pass_count = pass_count + 1;
            end else begin
                $display("  >> [FAIL] Scenario 7: Active-Low Reset Check");
                fail_count = fail_count + 1;
            end
            repeat (2000) @(posedge clk);
        end

        $display("\n======================================================================");
        $display("   VERIFICATION SUMMARY");
        $display("======================================================================");
        $display("   Total Scenarios Tested : %0d", pass_count + fail_count);
        $display("   Passed                 : %0d", pass_count);
        $display("   Failed                 : %0d", fail_count);
        $display("----------------------------------------------------------------------");
        if (fail_count == 0 && pass_count == 7)
            $display("   RESULT: >>> ALL 7 TEST SCENARIOS PASSED SUCCESSFULLY! <<<");
        else
            $display("   RESULT: >>> TESTBENCH FAILED WITH %0d ERRORS! <<<", fail_count);
        $display("======================================================================\n");

        $finish;
    end

endmodule
