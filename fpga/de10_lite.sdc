# ==============================================================================
# Timing Constraints for Terasic DE10-Lite (50 MHz System Clock)
# Top Module: fpga_wrapper
# ==============================================================================

# 50 MHz onboard clock (MAX10_CLK1_50 -> PIN_P11)
create_clock -name clk_i -period 20.000 [get_ports {clk_i}]
derive_clock_uncertainty

# Async inputs/outputs (push button, UART, LEDs)
set_false_path -from [get_ports {btn_rst_i uart_rx_i}]
set_false_path -to   [get_ports {uart_tx_o led_ack_o led_err_auth_o led_err_replay_o led_alive_o}]
