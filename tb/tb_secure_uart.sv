// =============================================================================
// Module: tb_secure_uart
// Description: Self-Checking SystemVerilog Testbench for secure_uart_top
//              - Parameterized for 50 MHz Clock & 115200 Baud Rate
//              - Accurate UART 8N1 bit-banging tasks (send and receive)
//              - Loads golden test vectors from tb/test_vectors.hex
//              - Tests 4 critical security scenarios:
//                  1) Normal Encrypt + Generate MAC (ACK)
//                  2) Normal Decrypt + Verify MAC (ACK)
//                  3) Tampering Attack (ERR_AUTH)
//                  4) Replay Attack (ERR_REPLAY)
//              - Generates VCD waveform at tb/wave.vcd
// Course: Aplikasi Sistem Digital (ACK3DAB3)
// Author: Aldi (Verification & FPGA Integration Lead)
// =============================================================================

`timescale 1ns / 1ps

module tb_secure_uart;

    // Simulation Parameters
    localparam int CLK_FREQ      = 50_000_000;
    localparam int BAUD_RATE     = 115_200;
    localparam real CLK_PERIOD   = 20.0; // 50 MHz -> 20 ns period
    localparam int CLKS_PER_BIT  = CLK_FREQ / BAUD_RATE; // 434 clocks per bit

    // DUT Interface Signals
    logic clk;
    logic rst_n;
    logic rx;
    logic tx;
    logic status_ack;
    logic status_err_auth;
    logic status_err_replay;

    // Testbench Memory to hold 4 scenarios * 30 bytes = 120 bytes
    logic [7:0] test_mem [0:119];

    // Statistics
    int pass_count = 0;
    int fail_count = 0;

    // Instantiate DUT
    secure_uart_top #(
        .CLK_FREQ(CLK_FREQ),
        .BAUD_RATE(BAUD_RATE),
        .KEY(80'h0123456789ABCDEF0123)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .rx(rx),
        .tx(tx),
        .status_ack(status_ack),
        .status_err_auth(status_err_auth),
        .status_err_replay(status_err_replay)
    );

    // 50 MHz Clock Generation
    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD / 2.0) clk = ~clk;
    end

    // =========================================================================
    // UART Bit-Banging Tasks (8N1, LSB First)
    // =========================================================================

    // Send single UART byte on rx pin
    task automatic uart_send_byte(input logic [7:0] data);
        int bit_idx;
        begin
            // Start bit (0)
            rx = 1'b0;
            repeat (CLKS_PER_BIT) @(posedge clk);

            // 8 Data bits (LSB first)
            for (bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin
                rx = data[bit_idx];
                repeat (CLKS_PER_BIT) @(posedge clk);
            end

            // Stop bit (1)
            rx = 1'b1;
            repeat (CLKS_PER_BIT) @(posedge clk);
        end
    endtask

    // Receive single UART byte from tx pin
    task automatic uart_recv_byte(output logic [7:0] data, input int timeout_clks = 500_000);
        int count;
        int bit_idx;
        begin
            count = 0;
            // 1. Wait for falling edge / start bit (0)
            while (tx !== 1'b0) begin
                @(posedge clk);
                count = count + 1;
                if (count > timeout_clks) begin
                    $display("    [ERROR] Timeout waiting for UART start bit on tx line!");
                    data = 8'hFF;
                    return;
                end
            end

            // 2. Align to center of start bit
            repeat (CLKS_PER_BIT / 2) @(posedge clk);

            // 3. Sample 8 data bits at center of each bit period
            for (bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin
                repeat (CLKS_PER_BIT) @(posedge clk);
                data[bit_idx] = tx;
            end

            // 4. Move to center of stop bit
            repeat (CLKS_PER_BIT) @(posedge clk);

            // 5. Complete remaining half stop bit to return to idle boundary
            repeat (CLKS_PER_BIT / 2) @(posedge clk);
        end
    endtask

    // Helper task to execute a test scenario
    task automatic run_scenario(
        input int scenario_num,
        input string scenario_title,
        input int base_offset
    );
        logic [7:0] in_frame [0:16];
        logic [7:0] exp_frame [0:12];
        logic [7:0] act_frame [0:12];
        bit scenario_ok;
        int i;
        begin
            scenario_ok = 1'b1;
            $display("----------------------------------------------------------------------");
            $display("Running Scenario %0d: %s", scenario_num, scenario_title);
            $display("----------------------------------------------------------------------");

            // Extract input frame and expected frame from test_mem
            for (i = 0; i < 17; i = i + 1) begin
                in_frame[i] = test_mem[base_offset + i];
            end
            for (i = 0; i < 13; i = i + 1) begin
                exp_frame[i] = test_mem[base_offset + 17 + i];
            end

            // Display Input Frame
            $write("  Transmitting Input Frame (17B): ");
            for (i = 0; i < 17; i = i + 1) $write("%02X ", in_frame[i]);
            $write("\n");

            // Send 17 bytes via UART RX
            for (i = 0; i < 17; i = i + 1) begin
                uart_send_byte(in_frame[i]);
            end

            // Receive 13 bytes from UART TX
            $display("  Receiving 13-Byte Response from DUT...");
            for (i = 0; i < 13; i = i + 1) begin
                uart_recv_byte(act_frame[i]);
            end

            // Display Expected vs Actual
            $write("  Expected Output (13B)         : ");
            for (i = 0; i < 13; i = i + 1) $write("%02X ", exp_frame[i]);
            $write("\n");

            $write("  Actual Output   (13B)         : ");
            for (i = 0; i < 13; i = i + 1) $write("%02X ", act_frame[i]);
            $write("\n");

            // Byte-by-byte comparison
            for (i = 0; i < 13; i = i + 1) begin
                if (act_frame[i] !== exp_frame[i]) begin
                    $display("  [MISMATCH] Byte %0d: Expected=0x%02X, Actual=0x%02X", i, exp_frame[i], act_frame[i]);
                    scenario_ok = 1'b0;
                end
            end

            // Check hardware status outputs
            if (exp_frame[0] == 8'h00) begin
                if (!status_ack || status_err_auth || status_err_replay) begin
                    $display("  [MISMATCH] Hardware status flags mismatch for ACK! ack=%b, err_auth=%b, err_replay=%b",
                             status_ack, status_err_auth, status_err_replay);
                    scenario_ok = 1'b0;
                end
            end else if (exp_frame[0] == 8'hE1) begin
                if (status_ack || !status_err_auth || status_err_replay) begin
                    $display("  [MISMATCH] Hardware status flags mismatch for ERR_AUTH! ack=%b, err_auth=%b, err_replay=%b",
                             status_ack, status_err_auth, status_err_replay);
                    scenario_ok = 1'b0;
                end
            end else if (exp_frame[0] == 8'hE2) begin
                if (status_ack || status_err_auth || !status_err_replay) begin
                    $display("  [MISMATCH] Hardware status flags mismatch for ERR_REPLAY! ack=%b, err_auth=%b, err_replay=%b",
                             status_ack, status_err_auth, status_err_replay);
                    scenario_ok = 1'b0;
                end
            end

            // Verdict
            if (scenario_ok) begin
                $display("  >> [PASS] Scenario %0d: %s", scenario_num, scenario_title);
                pass_count = pass_count + 1;
            end else begin
                $display("  >> [FAIL] Scenario %0d: %s", scenario_num, scenario_title);
                fail_count = fail_count + 1;
            end

            // Inter-frame gap delay
            repeat (2000) @(posedge clk);
        end
    endtask

    // =========================================================================
    // Main Verification Sequence
    // =========================================================================
    initial begin
        // Setup Waveform Dump
        $dumpfile("tb/wave.vcd");
        $dumpvars(0, tb_secure_uart);

        $display("\n======================================================================");
        $display("   STARTING SECURE UART VERIFICATION (W11 DELIVERABLE)");
        $display("   Role: Aldi (Verification & FPGA Integration Lead)");
        $display("   Clock: %0d MHz, Baud Rate: %0d, Clks/Bit: %0d", 
                 CLK_FREQ / 1_000_000, BAUD_RATE, CLKS_PER_BIT);
        $display("======================================================================");

        // Load test vectors generated by golden_model.py
        $readmemh("tb/test_vectors.hex", test_mem);

        // Initialize signals
        rx    = 1'b1; // UART Idle is High
        rst_n = 1'b0;

        // Apply Reset
        repeat (50) @(posedge clk);
        rst_n = 1'b1;
        repeat (100) @(posedge clk);

        // Execute 4 Scenarios
        run_scenario(1, "Normal Encrypt + Generate MAC (Expects ACK 0x00)", 0);
        run_scenario(2, "Normal Decrypt + Verify MAC (Expects ACK 0x00)", 30);
        run_scenario(3, "Tampering Attack (1-bit flipped in CT -> Expects ERR_AUTH 0xE1)", 60);
        run_scenario(4, "Replay Attack (Resend old Nonce -> Expects ERR_REPLAY 0xE2)", 90);

        // Final Summary
        $display("\n======================================================================");
        $display("   VERIFICATION SUMMARY");
        $display("======================================================================");
        $display("   Total Scenarios Tested : %0d", pass_count + fail_count);
        $display("   Passed                 : %0d", pass_count);
        $display("   Failed                 : %0d", fail_count);
        $display("----------------------------------------------------------------------");
        if (fail_count == 0 && pass_count == 4) begin
            $display("   RESULT: >>> ALL 4 TEST SCENARIOS PASSED SUCCESSFULLY! <<<");
        end else begin
            $display("   RESULT: >>> TESTBENCH FAILED WITH %0d ERRORS! <<<", fail_count);
        end
        $display("======================================================================\n");

        $finish;
    end

endmodule
