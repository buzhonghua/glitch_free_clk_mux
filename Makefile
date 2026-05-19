#=============================================================================
# Makefile for glitch-free clock mux simulation (Icarus Verilog)
#=============================================================================

RTL  = rtl/glitch_free_clock_mux.v
TB   = tb/tb_glitch_free_clock_mux.v
VCD  = tb_glitch_free_clock_mux.vcd
BIN  = simv

.PHONY: all run clean view

all: run

$(BIN): $(RTL) $(TB)
	iverilog -g2012 -Wall -o $(BIN) $(RTL) $(TB)

run: $(BIN)
	vvp $(BIN)

view: run
	gtkwave $(VCD) &

clean:
	rm -f $(BIN) $(VCD)
