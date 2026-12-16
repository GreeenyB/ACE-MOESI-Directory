# 80 MHz Clock Constraint for 4-Core AMBA 4 ACE MOESI Directory Coherence Subsystem
create_clock -name clk -period 12.500 [get_ports {clk}]
derive_clock_uncertainty
set_false_path -from [get_ports {rst_n start_i}]
set_false_path -to   [get_ports {bist_done_o bist_pass_o bist_err_o protocol_fault_o hb_led_o}]
