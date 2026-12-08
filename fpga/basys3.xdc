## =============================================================================
## Board      : Digilent Basys 3 (Xilinx Artix-7 XC7A35T-1CPG236C)
## Top Module : fpga_wrapper (fpga/fpga_wrapper.sv)
## Course     : Aplikasi Sistem Digital (ACK3DAB3) - Deliverable W12
## Author     : Aldi (Verification & FPGA Integration Lead)
##
## IMPORTANT - Vivado Synthesis Parameters (Generics) for Basys 3 (100 MHz):
##   Run in Vivado Tcl Console before Synthesis (or set in Settings -> Synthesis -> Generics):
##     set_property generic {BOARD_CLK_HZ=100000000 RST_ACTIVE_LOW=0} [current_fileset]
## =============================================================================

## Configuration Bank Voltage
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

## 100 MHz System Clock (W5)
set_property -dict { PACKAGE_PIN W5   IOSTANDARD LVCMOS33 } [get_ports { clk_i }]
create_clock -add -name sys_clk_pin -period 10.00 -waveform {0 5} [get_ports { clk_i }]

## Reset Push Button - Center Button btnC (U18, Active-HIGH -> RST_ACTIVE_LOW = 0)
set_property -dict { PACKAGE_PIN U18  IOSTANDARD LVCMOS33 } [get_ports { btn_rst_i }]

## Onboard FTDI USB-UART Bridge (115200 8N1)
## B18 = RsRx (Data from PC TX -> FPGA RX input)
## A18 = RsTx (Data from FPGA TX output -> PC RX)
set_property -dict { PACKAGE_PIN B18  IOSTANDARD LVCMOS33 } [get_ports { uart_rx_i }]
set_property -dict { PACKAGE_PIN A18  IOSTANDARD LVCMOS33 } [get_ports { uart_tx_o }]

## Status & Heartbeat LEDs (LD0..LD3)
set_property -dict { PACKAGE_PIN U16  IOSTANDARD LVCMOS33 } [get_ports { led_ack_o }]
set_property -dict { PACKAGE_PIN E19  IOSTANDARD LVCMOS33 } [get_ports { led_err_auth_o }]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { led_err_replay_o }]
set_property -dict { PACKAGE_PIN V19  IOSTANDARD LVCMOS33 } [get_ports { led_alive_o }]
