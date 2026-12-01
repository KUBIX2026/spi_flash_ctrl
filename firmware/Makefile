CC        ?= gcc
IVERILOG  ?= iverilog
VPI_CC    ?= iverilog-vpi
VVP       ?= vvp

CFLAGS    := -Wall -Wextra -Werror -std=c99 -O2 -I$(CURDIR)/driver
RTL_DIR   := $(CURDIR)/../rtl
TESTS_DIR := $(CURDIR)/tests
DRIVERS   := $(CURDIR)/driver/spiflash.c

RTL_SRCS  := \
	$(RTL_DIR)/w25q128jv_model.v \
	$(RTL_DIR)/spi_master.v \
	$(RTL_DIR)/spi_flash_ctrl.v \
	$(RTL_DIR)/perip_spiflash.v

UNIT_BIN  := $(TESTS_DIR)/test_spiflash_unit
COSIM_VVP := $(TESTS_DIR)/cosim_tb.vvp
COSIM_VPI := $(TESTS_DIR)/cosim_vpi.vpi

.PHONY: all test cosim demo-check clean

all: test cosim demo-check

$(UNIT_BIN): $(TESTS_DIR)/test_spiflash_unit.c $(DRIVERS) $(CURDIR)/driver/spiflash.h
	$(CC) $(CFLAGS) -DSPIFLASH_MMIO_CUSTOM \
		$(TESTS_DIR)/test_spiflash_unit.c $(DRIVERS) -o $@

test: $(UNIT_BIN)
	$(UNIT_BIN) | tee $(TESTS_DIR)/unit.log
	grep -q "UNIT_RESULT: PASS" $(TESTS_DIR)/unit.log

$(COSIM_VPI): $(TESTS_DIR)/cosim_vpi.c $(TESTS_DIR)/test_spiflash_cosim.c $(DRIVERS) $(CURDIR)/driver/spiflash.h
	cd $(TESTS_DIR) && $(VPI_CC) --name=cosim_vpi \
		-std=c99 -DSPIFLASH_MMIO_CUSTOM -I$(CURDIR)/driver \
		cosim_vpi.c test_spiflash_cosim.c $(DRIVERS) -lpthread

$(COSIM_VVP): $(TESTS_DIR)/cosim_tb.v $(RTL_SRCS)
	$(IVERILOG) -g2001 -Wall -DBENCH -o $@ $(TESTS_DIR)/cosim_tb.v $(RTL_SRCS)

cosim: $(COSIM_VPI) $(COSIM_VVP)
	cd $(TESTS_DIR) && $(VVP) -M. -mcosim_vpi cosim_tb.vvp | tee cosim.log
	grep -q "COSIM_RESULT: PASS" $(TESTS_DIR)/cosim.log

demo-check:
	$(CC) -Wall -Wextra -Werror -std=c99 -ffreestanding -I$(CURDIR)/driver \
		-c $(CURDIR)/driver/spiflash.c -o $(TESTS_DIR)/spiflash_freestanding.o
	$(CC) -Wall -Wextra -Werror -std=c99 -ffreestanding -I$(CURDIR)/driver \
		-c $(CURDIR)/examples/flash_demo/main.c -o $(TESTS_DIR)/flash_demo_main.o
	$(CC) -Wall -Wextra -Werror -std=c99 -ffreestanding -DSPIFLASH_HOST_CHECK -I$(CURDIR)/driver \
		-c $(CURDIR)/examples/fpga_bringup_test/main.c -o $(TESTS_DIR)/fpga_bringup_main.o

clean:
	rm -f $(UNIT_BIN) $(COSIM_VVP) \
		$(TESTS_DIR)/*.vpi $(TESTS_DIR)/*.so $(TESTS_DIR)/*.o \
		$(TESTS_DIR)/*.vcd $(TESTS_DIR)/*.log \
		$(CURDIR)/*.vpi $(CURDIR)/*.o
