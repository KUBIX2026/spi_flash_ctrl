TARGET = perip_spiflash
OBJS = spi_master.v spi_flash_ctrl.v perip_spiflash.v
TB_SRCS = w25q128jv_model.v $(TARGET)_tb.v
YOSYS_DATADIR = $(shell yosys-config --datdir 2>/dev/null)
ECP5_SYS_DIR = $(if $(wildcard $(YOSYS_DATADIR)/lattice/cells_sim_ecp5.v),$(YOSYS_DATADIR)/lattice,$(YOSYS_DATADIR)/ecp5)
ECP5_INC = $(if $(wildcard ./lattice_sim/cells_sim_ecp5.v),-I ./lattice_sim,-I $(ECP5_SYS_DIR) -DNO_INCLUDES)
ECP5_CELLS = $(if $(wildcard ./lattice_sim/cells_sim_ecp5.v),./lattice_sim/cells_sim_ecp5.v,$(ECP5_SYS_DIR)/common_sim.vh $(ECP5_SYS_DIR)/ccu2c_sim.vh $(ECP5_SYS_DIR)/cells_ff.vh $(ECP5_SYS_DIR)/cells_io.vh)
IVERILOG_FLAGS = -g2001 -Wall

.PHONY: all compile sim sim_cli waves synth_ecp5 sim_post_syn svg clean

all: sim_cli

compile: $(OBJS)
	iverilog $(IVERILOG_FLAGS) -s $(TARGET) -o $(TARGET).vvp $(OBJS)

sim_cli: $(OBJS) $(TB_SRCS)
	rm -f a.out $(TARGET)_tb.vcd $(TARGET)_tb.vvp sim.log
	iverilog $(IVERILOG_FLAGS) -DBENCH -s $(TARGET)_tb -o $(TARGET)_tb.vvp $(TB_SRCS) $(OBJS)
	vvp $(TARGET)_tb.vvp | tee sim.log
	grep -q "OVERALL_RESULT: PASS" sim.log

sim: $(OBJS) $(TB_SRCS)
	rm -f a.out $(TARGET)_tb.vcd sim.log
	iverilog $(IVERILOG_FLAGS) -DBENCH -s $(TARGET)_tb -o a.out $(TB_SRCS) $(OBJS)
	vvp a.out | tee sim.log
	grep -q "OVERALL_RESULT: PASS" sim.log
	if [ -n "$$DISPLAY" ] || [ -n "$$WAYLAND_DISPLAY" ]; then \
		if [ -f $(TARGET)_tb.gtkw ]; then gtkwave $(TARGET)_tb.vcd $(TARGET)_tb.gtkw; \
		elif [ -f waves/$(TARGET)_tb.gtkw ]; then gtkwave $(TARGET)_tb.vcd waves/$(TARGET)_tb.gtkw; \
		else gtkwave $(TARGET)_tb.vcd; fi; \
	else \
		echo "No DISPLAY/WAYLAND_DISPLAY detected; skipping GTKWave GUI."; \
	fi

waves:
	if [ -n "$$DISPLAY" ] || [ -n "$$WAYLAND_DISPLAY" ]; then \
		if [ -f $(TARGET)_tb.gtkw ]; then gtkwave $(TARGET)_tb.vcd $(TARGET)_tb.gtkw; \
		elif [ -f waves/$(TARGET)_tb.gtkw ]; then gtkwave $(TARGET)_tb.vcd waves/$(TARGET)_tb.gtkw; \
		else gtkwave $(TARGET)_tb.vcd; fi; \
	else \
		echo "No DISPLAY/WAYLAND_DISPLAY detected; cannot launch GTKWave GUI."; \
	fi

synth_ecp5: $(OBJS)
	yosys -v3 -l synth.log -p "read_verilog $(OBJS); synth_ecp5 -top $(TARGET); stat; write_json $(TARGET).json"

sim_post_syn: $(OBJS) $(TB_SRCS)
	rm -f a.out $(TARGET)_tb.vcd sim_post_syn.log $(TARGET)_synth.v
	yosys -v3 -l synth.log -p 'synth_ecp5 -top $(TARGET) -json $(TARGET).json; write_verilog -attr2comment $(TARGET)_synth.v' $(OBJS)
	iverilog -g2012 -DNO_SPECIFY -DPOS_SYNTH -s $(TARGET)_tb $(ECP5_INC) -o a.out $(TB_SRCS) $(TARGET)_synth.v $(ECP5_CELLS)
	vvp a.out | tee sim_post_syn.log
	grep -q "OVERALL_RESULT: PASS" sim_post_syn.log
	if [ -n "$$DISPLAY" ] || [ -n "$$WAYLAND_DISPLAY" ]; then \
		if [ -f $(TARGET)_tb.gtkw ]; then gtkwave $(TARGET)_tb.vcd $(TARGET)_tb.gtkw; \
		elif [ -f waves/$(TARGET)_tb.gtkw ]; then gtkwave $(TARGET)_tb.vcd waves/$(TARGET)_tb.gtkw; \
		else gtkwave $(TARGET)_tb.vcd; fi; \
	else \
		echo "No DISPLAY/WAYLAND_DISPLAY detected; skipping GTKWave GUI."; \
	fi

svg: $(OBJS)
	rm -rf *.svg *_out* *.dot
	yosys -p "prep -top $(TARGET); memory_map; opt; opt_expr; techmap; abc -g AND,OR,XOR; write_json $(TARGET).json" $(OBJS)
	yosys -p "read_verilog $(OBJS); hierarchy -top $(TARGET); proc; memory_map; opt; opt_expr; techmap; abc -g AND,OR,XOR; show -format dot -prefix $(TARGET)_out"
	if command -v netlistsvg >/dev/null 2>&1; then netlistsvg $(TARGET).json -o $(TARGET).svg; else echo "NOTE: install netlistsvg (paru -S netlistsvg-git) to render $(TARGET).svg"; fi

clean:
	rm -rf *.out *.vcd *.fst *.vvp *.svg *_out* *.json *.dot *.log *_synth.v abc.history ../abc.history
