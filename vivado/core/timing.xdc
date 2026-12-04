# Standalone core clock: 240 MHz.
create_clock -name i_clk -period 4.166 -waveform {0.000 2.083} [get_ports {i_clk}]
