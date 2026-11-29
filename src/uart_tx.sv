// =============================================================================
// Module: uart_tx
// Description: UART 8N1 Transmitter (LSB first)
// Course: Aplikasi Sistem Digital (ACK3DAB3)
// Author: Aldi (Verification & FPGA Integration Lead)
// =============================================================================

`timescale 1ns / 1ps

module uart_tx #(
    parameter int CLK_FREQ  = 50_000_000,
    parameter int BAUD_RATE = 115_200
)(
    input  logic       clk,
    input  logic       rst_n,
    input  logic       start,
    input  logic [7:0] data_in,
    output logic       tx,
    output logic       busy,
    output logic       done
);

    localparam int CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;

    typedef enum logic [1:0] {
        TX_IDLE  = 2'b00,
        TX_START = 2'b01,
        TX_DATA  = 2'b10,
        TX_STOP  = 2'b11
    } tx_state_t;

    tx_state_t   state;
    int unsigned clk_cnt;
    logic [2:0]  bit_idx;
    logic [7:0]  tx_shift;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= TX_IDLE;
            clk_cnt  <= 0;
            bit_idx  <= 3'd0;
            tx_shift <= 8'd0;
            tx       <= 1'b1;
            busy     <= 1'b0;
            done     <= 1'b0;
        end else begin
            done <= 1'b0; // Default pulse
            case (state)
                TX_IDLE: begin
                    tx   <= 1'b1;
                    busy <= 1'b0;
                    if (start) begin
                        tx_shift <= data_in;
                        busy     <= 1'b1;
                        state    <= TX_START;
                        clk_cnt  <= 0;
                    end
                end

                TX_START: begin
                    tx <= 1'b0; // Start bit
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= 0;
                        bit_idx <= 3'd0;
                        state   <= TX_DATA;
                    end else begin
                        clk_cnt <= clk_cnt + 1;
                    end
                end

                TX_DATA: begin
                    tx <= tx_shift[bit_idx]; // LSB first
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= 0;
                        if (bit_idx == 3'd7) begin
                            state <= TX_STOP;
                        end else begin
                            bit_idx <= bit_idx + 3'd1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1;
                    end
                end

                TX_STOP: begin
                    tx <= 1'b1; // Stop bit
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= 0;
                        state   <= TX_IDLE;
                        busy    <= 1'b0;
                        done    <= 1'b1;
                    end else begin
                        clk_cnt <= clk_cnt + 1;
                    end
                end

                default: state <= TX_IDLE;
            endcase
        end
    end

endmodule
