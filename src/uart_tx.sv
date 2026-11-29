// uart_tx.sv -- UART transmitter, 8N1, LSB first.
// Pulse start_i for 1 cycle while busy_o = 0; data_i is sampled on that cycle.
module uart_tx #(
    parameter int CLKS_PER_BIT = 434          // CLK_HZ / BAUD
) (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       start_i,
    input  logic [7:0] data_i,
    output logic       tx_o,
    output logic       busy_o
);

    typedef enum logic [1:0] {T_IDLE, T_START, T_DATA, T_STOP} t_state_t;
    t_state_t t_state;

    logic [15:0] clk_cnt;
    logic [2:0]  bit_idx;
    logic [7:0]  shift;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            t_state <= T_IDLE;
            clk_cnt <= '0;
            bit_idx <= '0;
            shift   <= '0;
            tx_o    <= 1'b1;
        end else begin
            case (t_state)
                T_IDLE: begin
                    tx_o    <= 1'b1;
                    clk_cnt <= '0;
                    bit_idx <= '0;
                    if (start_i) begin
                        shift   <= data_i;
                        tx_o    <= 1'b0;                        // start bit
                        t_state <= T_START;
                    end
                end
                T_START: begin
                    if (clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        clk_cnt <= '0;
                        tx_o    <= shift[0];                    // bit 0
                        shift   <= {1'b0, shift[7:1]};
                        t_state <= T_DATA;
                    end else clk_cnt <= clk_cnt + 16'd1;
                end
                T_DATA: begin
                    if (clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        clk_cnt <= '0;
                        if (bit_idx == 3'd7) begin
                            tx_o    <= 1'b1;                    // stop bit
                            t_state <= T_STOP;
                        end else begin
                            tx_o    <= shift[0];
                            shift   <= {1'b0, shift[7:1]};
                            bit_idx <= bit_idx + 3'd1;
                        end
                    end else clk_cnt <= clk_cnt + 16'd1;
                end
                T_STOP: begin
                    if (clk_cnt == 16'(CLKS_PER_BIT - 1)) begin
                        clk_cnt <= '0;
                        t_state <= T_IDLE;
                    end else clk_cnt <= clk_cnt + 16'd1;
                end
                default: t_state <= T_IDLE;
            endcase
        end
    end

    assign busy_o = (t_state != T_IDLE);

endmodule
