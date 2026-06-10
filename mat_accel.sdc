# 100 MHz target constraint; the Fmax report tells you the actual achievable clock.
create_clock -period 10.0 -name clk [get_ports clk]
