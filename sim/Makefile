.PHONY: all sanity uvm uvm-waves check-vivado clean help

# =============================================================================
# Shared RTL Configuration
# =============================================================================
BUILD_DIR       := behav
RTL_DIR         := ../src/rtl
RTL_INCLUDE_DIR := ../include

# Optional: space-separated explicit RTL files (defaults to all *.sv under RTL_DIR)
RTL_FILES       ?=
INCLUDE_DIRS    ?= $(RTL_INCLUDE_DIR)
DEFINES         ?=

# =============================================================================
# Sanity Test Configuration (Icarus Verilog - No Vivado Required)
# =============================================================================
TEST            ?= ../tests/sanity/continuous_fire/fire_cont_tb.sv
TOP             ?= $(basename $(notdir $(TEST)))

IVERILOG        ?= iverilog
VVP             ?= vvp

SANITY_WORK_DIR := $(BUILD_DIR)/$(TOP)
SANITY_TARGET   := $(SANITY_WORK_DIR)/$(TOP).vvp

# =============================================================================
# UVM Simulation Configuration (Vivado XSim)
# =============================================================================
UVM_TEST        ?= vlp16_nominal_test
UVM_VERBOSITY   ?= UVM_MEDIUM
UVM_TOP         ?= tb_top
UVM_DIR         ?= ../tb/uvm
UVM_IF          ?= $(UVM_DIR)/lidar_if.sv
UVM_PKG         ?= $(UVM_DIR)/lidar_uvm_pkg.sv
UVM_TB_TOP      ?= ../tb/tb_top.sv
UVM_TCL         ?= tcl/run_xsim.tcl
USE_UNISIMS     ?= 0

XVLOG           ?= xvlog
XELAB           ?= xelab
XSIM            ?= xsim

UVM_WORK_DIR    := $(BUILD_DIR)/uvm
UVM_SNAPSHOT    := $(UVM_TOP)_uvm_sim

# =============================================================================
# Source Discovery & Flags
# =============================================================================
rwildcard = $(foreach dir,$(wildcard $(1:=/*)),\
	$(call rwildcard,$(dir),$(2)) $(filter $(subst *,%,$(2)),$(dir)))

ifeq ($(strip $(RTL_FILES)),)
	RTL_SOURCES := $(call rwildcard,$(RTL_DIR),*.sv)
else
	RTL_SOURCES := $(RTL_FILES)
endif

# Icarus Verilog flags
IVERILOG_INC   := $(foreach dir,$(INCLUDE_DIRS),-I$(dir))
IVERILOG_FLAGS := -g2012 -s $(TOP) $(IVERILOG_INC) $(DEFINES)

# Vivado flags (abspath prevents relative-path breakage after cd into behav/uvm)
RTL_SOURCES_ABS := $(abspath $(RTL_SOURCES))
UVM_SOURCES_ABS := $(abspath $(UVM_IF) $(UVM_PKG) $(UVM_TB_TOP))
XVLOG_INC       := $(foreach dir,$(INCLUDE_DIRS) $(UVM_DIR),-i "$(abspath $(dir))")
XVLOG_FLAGS     := -sv -L uvm $(XVLOG_INC) $(DEFINES)

XELAB_FLAGS     := -debug typical -top $(UVM_TOP) -L uvm -snapshot $(UVM_SNAPSHOT)
ifeq ($(USE_UNISIMS),1)
	XELAB_FLAGS += -top glbl -L unisims_ver
endif

# Use tclbatch if sim/tcl/run_xsim.tcl exists; otherwise fall back to -runall
ifneq ($(wildcard $(UVM_TCL)),)
	XSIM_RUN_FLAGS := -tclbatch "$(abspath $(UVM_TCL))"
else
	XSIM_RUN_FLAGS := -runall
endif

# =============================================================================
# Platform-Specific Helpers
# =============================================================================
ifeq ($(OS),Windows_NT)
	mkdir_p      = if not exist "$(subst /,\,$(1))" mkdir "$(subst /,\,$(1))"
	CLEAN        = powershell -NoProfile -Command "if (Test-Path -LiteralPath '$(BUILD_DIR)') { Get-ChildItem -LiteralPath '$(BUILD_DIR)' -Force | Remove-Item -Recurse -Force }"
	CHECK_VIVADO = where $(XVLOG) >nul 2>nul || (echo Error: Vivado ($(XVLOG)) not found in PATH. Open Vivado Tcl Shell or add Vivado/bin to PATH. && exit 1)
	LAUNCH_WAVES = start "" $(XSIM) --gui $(UVM_SNAPSHOT).wdb
else
	mkdir_p      = mkdir -p "$(1)"
	CLEAN        = find $(BUILD_DIR) -mindepth 1 -delete
	CHECK_VIVADO = command -v $(XVLOG) >/dev/null 2>&1 || { echo "Error: Vivado ($(XVLOG)) not found in PATH. Run 'source .../settings64.sh' first."; exit 1; }
	LAUNCH_WAVES = $(XSIM) --gui $(UVM_SNAPSHOT).wdb &
endif

# =============================================================================
# Targets
# =============================================================================
all: sanity

sanity:
	@$(call mkdir_p,$(SANITY_WORK_DIR))
	$(IVERILOG) $(IVERILOG_FLAGS) -o $(SANITY_TARGET) $(RTL_SOURCES) $(TEST)
	$(VVP) $(SANITY_TARGET)

check-vivado:
	@$(CHECK_VIVADO)

uvm: check-vivado
	@$(call mkdir_p,$(UVM_WORK_DIR))
	cd "$(UVM_WORK_DIR)" && $(XVLOG) $(XVLOG_FLAGS) $(RTL_SOURCES_ABS) $(UVM_SOURCES_ABS)
	cd "$(UVM_WORK_DIR)" && $(XELAB) $(XELAB_FLAGS)
	cd "$(UVM_WORK_DIR)" && $(XSIM) $(UVM_SNAPSHOT) $(XSIM_RUN_FLAGS) \
		-testplusarg "UVM_TESTNAME=$(UVM_TEST)" \
		-testplusarg "UVM_VERBOSITY=$(UVM_VERBOSITY)"

uvm-waves: check-vivado
	cd "$(UVM_WORK_DIR)" && $(LAUNCH_WAVES)

clean:
	@$(CLEAN)

help:
	@echo "=== Sanity Tests (Icarus Verilog) ==="
	@echo "  make sanity"
	@echo "  make TEST=../tests/sanity/other/other_tb.sv sanity"
	@echo "  make RTL_FILES='../src/rtl/ping_pong/ping_pong_crtl.sv' sanity"
	@echo "  make DEFINES='-DFAST_SIM=1' sanity"
	@echo ""
	@echo "=== UVM Tests (Vivado XSim) ==="
	@echo "  make uvm"
	@echo "  make uvm UVM_TEST=vlp16_overlap_test"
	@echo "  make uvm UVM_TEST=vlp16_nominal_test UVM_VERBOSITY=UVM_HIGH"
	@echo "  make uvm USE_UNISIMS=1   (enable glbl + unisims_ver for MMCM/ODELAYE2)"
	@echo "  make uvm-waves           (open waveform .wdb in Vivado XSim GUI)"
	@echo ""
	@echo "=== Maintenance ==="
	@echo "  make clean               (wipe behav/ contents while keeping the folder)"