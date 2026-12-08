## =============================================================================
## Board      : Digilent Arty A7-35T / A7-100T (XC7A35TICSG324-1L / XC7A100TCSG324-1)
## Top Module : fpga_wrapper (fpga/fpga_wrapper.sv)
## Course     : Aplikasi Sistem Digital (ACK3DAB3) - Deliverable W12
## Author     : Aldi (Verification & FPGA Integration Lead)
##
## IMPORTANT - Vivado Synthesis Parameters (Generics) for Arty A7 (100 MHz):
##   Run in Vivado Tcl Console before Synthesis (or set in Settings -> Synthesis -> Generics):
##     set_property generic {BOARD_CLK_HZ=100000000 RST_ACTIVE_LOW=0} [current_fileset]
## =============================================================================

## Configuration Bank Voltage
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

## 100 MHz System Clock (E3)
set_property -dict { PACKAGE_PIN E3   IOSTANDARD LVCMOS33 } [get_ports { clk_i }]
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { clk_i }]

## Reset Push Button - BTN0 (D9, Active-HIGH -> RST_ACTIVE_LOW = 0)
set_property -dict { PACKAGE_PIN D9   IOSTANDARD LVCMOS33 } [get_ports { btn_rst_i }]
## Alternative: Dedicated red RESET button CK_RST (C2, Active-LOW -> set RST_ACTIVE_LOW = 1 if used)
# set_property -dict { PACKAGE_PIN C2   IOSTANDARD LVCMOS33 } [get_ports { btn_rst_i }]

## Onboard FTDI USB-UART Bridge (115200 8N1)
## Note on Digilent Arty A7 schematic naming:
##   A9  = Sch=uart_txd_in  (FTDI TX -> FPGA RX input)
##   D10 = Sch=uart_rxd_out (FPGA TX output -> FTDI RX)
set_property -dict { PACKAGE_PIN A9   IOSTANDARD LVCMOS33 } [get_ports { uart_rx_i }]
set_property -dict { PACKAGE_PIN D10  IOSTANDARD LVCMOS33 } [get_ports { uart_tx_o }]

## Status & Heartbeat Monochromatic Green LEDs (LD4..LD7)
set_property -dict { PACKAGE_PIN H5   IOSTANDARD LVCMOS33 } [get_ports { led_ack_o }]
set_property -dict { PACKAGE_PIN J5   IOSTANDARD LVCMOS33 } [get_ports { led_err_auth_o }]
set_property -dict { PACKAGE_PIN T9   IOSTANDARD LVCMOS33 } [get_ports { led_err_replay_o }]
set_property -dict { PACKAGE_PIN T10  IOSTANDARD LVCMOS33 } [get_ports { led_alive_o }]
