// =============================================================================
// Module: uart_rx
// Description: UART 8N1 Receiver with mid-bit oversampling
// Course: Aplikasi Sistem Digital (ACK3DAB3)
// Author: Aldi (Verification & FPGA Integration Lead)
// =============================================================================

`timescale 1ns / 1ps

module uart_rx #(
    parameter int CLK_FREQ  = 50_000_000,
    parameter int BAUD_RATE = 115_200
)(
    input  logic       clk,
    input  logic       rst_n,
    input  logic       rx,
    output logic [7:0] data_out,
    output logic       valid
);

    localparam int CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam int MID_BIT      = CLKS_PER_BIT / 2;

    typedef enum logic [1:0] {
        RX_IDLE  = 2'b00,
        RX_START = 2'b01,
        RX_DATA  = 2'b10,
        RX_STOP  = 2'b11
    } rx_state_t;

    rx_state_t state;
    int unsigned clk_cnt;
    logic [2:0]  bit_idx;
    logic [7:0]  rx_shift;
    logic        rx_sync_1, rx_sync_2;

    // 2-stage synchronizer for meta-stability avoidance
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_sync_1 <= 1'b1;
            rx_sync_2 <= 1'b1;
        end else begin
            rx_sync_1 <= rx;
            rx_sync_2 <= rx_sync_1;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= RX_IDLE;
            clk_cnt  <= 0;
            bit_idx  <= 3'd0;
            rx_shift <= 8'd0;
            data_out <= 8'd0;
            valid    <= 1'b0;
        end else begin
            valid <= 1'b0; // Default pulse
            case (state)
                RX_IDLE: begin
                    clk_cnt <= 0;
                    bit_idx <= 3'd0;
                    if (rx_sync_2 == 1'b0) begin
                        state <= RX_START;
                    end
                end

                RX_START: begin
                    if (clk_cnt == MID_BIT) begin
                        if (rx_sync_2 == 1'b0) begin
                            clk_cnt <= 0;
                            state   <= RX_DATA;
                        end else begin
                            state   <= RX_IDLE; // False start glitch
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1;
                    end
                end

                RX_DATA: begin
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt  <= 0;
                        rx_shift[bit_idx] <= rx_sync_2;
                        if (bit_idx == 3'd7) begin
                            state <= RX_STOP;
                        end else begin
                            bit_idx <= bit_idx + 3'd1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1;
                    end
                end

                RX_STOP: begin
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= 0;
                        state   <= RX_IDLE;
                        if (rx_sync_2 == 1'b1) begin
                            data_out <= rx_shift;
                            valid    <= 1'b1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1;
                    end
                end

                default: state <= RX_IDLE;
            endcase
        end
    end

endmodule
