# Standalone core clock: 250 MHz.
create_clock -name i_clk -period 4.000 -waveform {0.000 2.000} [get_ports {i_clk}]