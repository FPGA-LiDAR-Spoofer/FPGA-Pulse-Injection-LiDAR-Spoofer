.PHONY: all sanity uvm uvm-waves pointcloud uvm-cloud shape check-vivado check-python clean help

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
# Sanity Test Configuration (Icarus Verilog - No Vivado or Python Required)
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
UVM_VERBOSITY   ?= UVM_MEDIUM
UVM_DIR         ?= ../tests/uvm
UVM_IF          ?= $(UVM_DIR)/tb/lidar_if.sv
UVM_PKG         ?= $(UVM_DIR)/tb/lidar_uvm_pkg.sv
UVM_TCL         ?= tcl/run_xsim.tcl
USE_UNISIMS     ?= 0

# Optional parameter overrides (ping_pong DUT only; blank = tb_top defaults)
DELAY_TICKS       ?=
PULSE_WIDTH_TICKS ?=
COOLDOWN_TICKS    ?=

XVLOG           ?= xvlog
XELAB           ?= xelab
XSIM            ?= xsim

UVM_WORK_DIR    := $(BUILD_DIR)/uvm
UVM_TEST_ARGS_FILE := uvm_test_args.txt

# --- DUT registry -----------------------------------------------------------
# DUT selects the UVM top, its RTL file set, its default test, and whether it
# plays back a depth map. REQUIRED for any UVM target. Add an architecture by
# adding one ifeq block below.
UVM_GOALS := uvm uvm-cloud uvm-waves
ifneq ($(filter $(UVM_GOALS),$(MAKECMDGOALS)),)
  ifeq ($(strip $(DUT)),)
    $(error DUT not set. Use DUT=ping_pong or DUT=delay_ctrl, e.g. 'make uvm DUT=delay_ctrl')
  endif

  ifeq ($(DUT),ping_pong)
    DUT_TOP        := tb_top
    DUT_TB_FILE    := $(UVM_DIR)/tb/lidar_tb_top.sv
    DUT_RTL_FILES  := $(RTL_DIR)/sync_2ff.sv \
                      $(RTL_DIR)/edge_detector.sv \
                      $(RTL_DIR)/trigger_capture.sv \
                      $(RTL_DIR)/ping_pong/firing_fsm.sv \
                      $(RTL_DIR)/ping_pong/ping_pong_ctrl.sv
    DUT_UVM_TEST   := vlp16_10cyc_test
    DUT_USES_SHAPE := 0
  else ifeq ($(DUT),delay_ctrl)
    DUT_TOP        := lut_tb_top
    DUT_TB_FILE    := $(UVM_DIR)/tb/lut_tb_top.sv
    DUT_RTL_FILES  := $(RTL_DIR)/sync_2ff.sv \
                      $(RTL_DIR)/edge_detector.sv \
                      $(RTL_DIR)/trigger_capture.sv \
                      $(RTL_DIR)/delay_lut.sv \
                      $(RTL_DIR)/delay_ctrl/delay_ctrl.sv
    DUT_UVM_TEST   := vlp16_50cyc_test
    DUT_USES_SHAPE := 1
  else
    $(error Unknown DUT '$(DUT)'. Use DUT=ping_pong or DUT=delay_ctrl)
  endif

  DUT_SNAPSHOT := $(DUT_TOP)_uvm_sim
  UVM_TEST    ?= $(DUT_UVM_TEST)

  # Firing-cycle count follows the selected test by default:
  #   vlp16_<N>cyc_test     -> N
  #   vlp16_revolution_test -> 1808 (one 360deg rotation)
  # SHAPE_CYCLES=<n> on the command line overrides this.
  TEST_CYCLES := $(patsubst vlp16_%cyc_test,%,$(UVM_TEST))
  ifeq ($(TEST_CYCLES),$(UVM_TEST))
    ifeq ($(UVM_TEST),vlp16_revolution_test)
      TEST_CYCLES := 1808
    else
      TEST_CYCLES := 50
    endif
  endif
endif

# =============================================================================
# Python Virtual LiDAR Receiver Configuration (Point Cloud + VeloView PCAP)
# =============================================================================
PY_DIR          ?= virtual_lidar
SENSOR_PROFILE  ?= vlp16
SPOOFER_DIST    ?= 0.0
START_AZIMUTH   ?= 0.0
BG_WALL_M       ?= 0.0
PLOT            ?= 1
SHOW_PLOT       ?= 1
STREAM_UDP      ?= 0

UVM_TRACE_CSV   := $(UVM_WORK_DIR)/uvm_pulse_trace.csv
POINTCLOUD_DIR  := $(UVM_WORK_DIR)/pointcloud

# =============================================================================
# LUT-Driven Spoofer Depth Map (delay_ctrl DUT) -> shape_lut.mem
#
# Two generators, selected by SHAPE_SRC:
#   paint (default) -> shape_gen.py          : fast angle-space shapes
#                                              (wall/slab/sphere/pyramid/cone)
#   trace           -> object_to_delaymap.py : ray-traced 3D objects, geometric
#                                              (cone/sphere/tree/car/stopsign)
# =============================================================================
SHAPE_SRC       ?= paint
# Defaults to the test's own cycle count (TEST_CYCLES, set in the DUT registry);
# 50 when no UVM goal is on the command line (e.g. standalone `make shape`).
TEST_CYCLES     ?= 50
SHAPE_CYCLES    ?= $(TEST_CYCLES)
SHAPE_CHANNELS  ?= 16
LUT_MEM         := $(UVM_WORK_DIR)/shape_lut.mem

# delay_ctrl LUT size = firing cycles x channels. Passed to xelab as the DEPTH
# generic (sizes the BRAM and sets the firing cycle count), and the generators
# emit exactly this many slots. Widen SHAPE_CYCLES to fit wider objects.
LUT_DEPTH       := $(shell echo $$(( $(SHAPE_CYCLES) * $(SHAPE_CHANNELS) )))

# -- paint generator knobs (shape_gen.py) --
SHAPE_OBJECT    ?= slab
SHAPE_RANGE     ?= 8.0
SHAPE_DEPTH     ?= 3.0
SHAPE_SPAN      ?= 0.5

# -- trace generator knobs (object_to_delaymap.py) --
OBJ_OBJECT      ?= cone
OBJ_DIST        ?= 6.0
OBJ_HEIGHT      ?= 0.75
OBJ_RADIUS      ?= 0.25
SENSOR_HEIGHT   ?= 1.0
OBJ_POROSITY    ?= 0.0
OBJ_SEED        ?= 1

# The generators also emit lut_frame.svh (a `define LUT_FRAME_DEPTH) so the DUT
# sizes its LUT and firing-cycle count to the depth map.
LUT_FRAME_HDR   := $(UVM_WORK_DIR)/lut_frame.svh

PAINT_CMD = $(PYTHON) "$(PY_DIR)/shape_gen.py" --object $(SHAPE_OBJECT) --range $(SHAPE_RANGE) \
            --depth $(SHAPE_DEPTH) --span $(SHAPE_SPAN) --cycles $(SHAPE_CYCLES) \
            --channels $(SHAPE_CHANNELS) --out "$(LUT_MEM)" --depth-header "$(LUT_FRAME_HDR)"

TRACE_CMD = $(PYTHON) "$(PY_DIR)/object_to_delaymap.py" --object $(OBJ_OBJECT) \
            --dist $(OBJ_DIST) --obj-height $(OBJ_HEIGHT) --obj-radius $(OBJ_RADIUS) \
            --sensor-height $(SENSOR_HEIGHT) --porosity $(OBJ_POROSITY) --seed $(OBJ_SEED) \
            --cycles $(SHAPE_CYCLES) --channels $(SHAPE_CHANNELS) \
            --out "$(LUT_MEM)" --depth-header "$(LUT_FRAME_HDR)"

ifeq ($(SHAPE_SRC),trace)
  SHAPE_CMD = $(TRACE_CMD)
else
  SHAPE_CMD = $(PAINT_CMD)
endif

# Depth-map step run inside the uvm target, selected by the DUT registry:
# a no-op for DUTs that do not consume a LUT.
ifeq ($(DUT_USES_SHAPE),1)
  GEN_SHAPE = $(SHAPE_CMD)
else
  GEN_SHAPE = @echo "[$(DUT)] no depth map needed"
endif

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
UVM_RTL_SOURCES_ABS := $(foreach file,$(DUT_RTL_FILES),"$(abspath $(file))")
UVM_SOURCES_ABS     := $(foreach file,$(UVM_IF) $(UVM_PKG) $(DUT_TB_FILE),"$(abspath $(file))")
XVLOG_INC           := $(foreach dir,$(INCLUDE_DIRS) $(UVM_DIR) $(UVM_WORK_DIR),-i "$(abspath $(dir))")
XVLOG_FLAGS         := -sv -L uvm $(XVLOG_INC) $(DEFINES)

# ping_pong takes its timing from xelab generics; delay_ctrl takes its per-slot
# delay from shape_lut.mem but sizes its LUT (and, via NUM_CYCLES, the firing
# cycle count) from the DEPTH generic, so wider depth maps just work.
XELAB_GENERICS :=
ifeq ($(DUT),ping_pong)
ifneq ($(strip $(DELAY_TICKS)),)
	XELAB_GENERICS += -generic_top "DELAY_TICKS=$(DELAY_TICKS)"
endif
ifneq ($(strip $(PULSE_WIDTH_TICKS)),)
	XELAB_GENERICS += -generic_top "PULSE_WIDTH_TICKS=$(PULSE_WIDTH_TICKS)"
endif
ifneq ($(strip $(COOLDOWN_TICKS)),)
	XELAB_GENERICS += -generic_top "COOLDOWN_TICKS=$(COOLDOWN_TICKS)"
endif
endif
# delay_ctrl's DEPTH is set via a generated header (lut_frame.svh), not a
# generic, so it also works in Git Bash where generics cannot pass the .bat
# wrappers.

XELAB_FLAGS := -debug typical -timescale 1ns/1ps -top $(DUT_TOP) -L uvm $(XELAB_GENERICS) -snapshot $(DUT_SNAPSHOT)
ifeq ($(USE_UNISIMS),1)
	XELAB_FLAGS += -top glbl -L unisims_ver
endif

# Use tclbatch if sim/tcl/run_xsim.tcl exists; otherwise fall back to -runall
ifneq ($(wildcard $(UVM_TCL)),)
	XSIM_RUN_FLAGS := -tclbatch "$(abspath $(UVM_TCL))"
else
	XSIM_RUN_FLAGS := -runall
endif

# Python virtual receiver & visualizer flags
RX_FLAGS := --input "$(UVM_TRACE_CSV)" \
            --out-dir "$(POINTCLOUD_DIR)" \
            --sensor $(SENSOR_PROFILE) \
            --spoofer-dist $(SPOOFER_DIST) \
            --start-azimuth $(START_AZIMUTH) \
            --bg-wall-m $(BG_WALL_M) \
            --uvm-test "$(UVM_TEST)"
ifeq ($(STREAM_UDP),1)
	RX_FLAGS += --stream-udp
endif

VIS_FLAGS := --input "$(POINTCLOUD_DIR)/points.csv" \
             --save-png "$(POINTCLOUD_DIR)/pointcloud.png"
ifeq ($(SHOW_PLOT),0)
	VIS_FLAGS += --no-show
endif

# =============================================================================
# Platform-Specific Helpers
# =============================================================================
MSYS_UNSUPPORTED_ARGS := 0

ifeq ($(OS),Windows_NT)
	PYTHON ?= python
	ifneq ($(MSYSTEM),)
		mkdir_p        = mkdir -p "$(1)"
		CLEAN          = [ ! -d "$(BUILD_DIR)" ] || /usr/bin/find "$(BUILD_DIR)" -mindepth 1 -delete
		CHECK_VIVADO   = where.exe $(XVLOG).bat > /dev/null 2>&1 || { echo "Error: Vivado ($(XVLOG).bat) not found in PATH. Add Vivado/bin to PATH."; exit 1; }
		CHECK_PYTHON   = command -v $(PYTHON) > /dev/null 2>&1 || { echo "Error: Python ($(PYTHON)) not found in PATH."; exit 1; }
		XVLOG_CMD      = MSYS_NO_PATHCONV=1 cmd.exe /c $(XVLOG).bat
		XELAB_CMD      = MSYS_NO_PATHCONV=1 cmd.exe /c $(XELAB).bat
		XSIM_CMD       = MSYS_NO_PATHCONV=1 cmd.exe /c $(XSIM).bat
		# Vivado Windows .bat wrappers misparse key=value args when launched through MSYS/cmd.exe.
		XSIM_TEST_ARGS =
		LAUNCH_WAVES   = MSYS_NO_PATHCONV=1 cmd.exe /c start "" $(XSIM).bat --gui $(DUT_SNAPSHOT).wdb

		ifneq ($(UVM_VERBOSITY),UVM_MEDIUM)
			MSYS_UNSUPPORTED_ARGS := 1
		endif
		ifneq ($(strip $(XELAB_GENERICS)),)
			MSYS_UNSUPPORTED_ARGS := 1
		endif
	else
		mkdir_p        = if not exist "$(subst /,\,$(1))" mkdir "$(subst /,\,$(1))"
		CLEAN          = powershell -NoProfile -Command "if (Test-Path -LiteralPath '$(BUILD_DIR)') { Get-ChildItem -LiteralPath '$(BUILD_DIR)' -Force | Remove-Item -Recurse -Force }"
		CHECK_VIVADO   = where $(XVLOG) >nul 2>nul || (echo Error: Vivado ($(XVLOG)) not found in PATH. Open Vivado Tcl Shell or add Vivado/bin to PATH. && exit 1)
		CHECK_PYTHON   = where $(PYTHON) >nul 2>nul || (echo Error: Python ($(PYTHON)) not found in PATH. && exit 1)
		XVLOG_CMD      = $(XVLOG)
		XELAB_CMD      = $(XELAB)
		XSIM_CMD       = $(XSIM)
		XSIM_TEST_ARGS = -testplusarg "UVM_TESTNAME=$(UVM_TEST)" -testplusarg "UVM_VERBOSITY=$(UVM_VERBOSITY)"
		LAUNCH_WAVES   = start "" $(XSIM) --gui $(DUT_SNAPSHOT).wdb
	endif
else
	PYTHON         ?= python3
	mkdir_p         = mkdir -p "$(1)"
	CLEAN           = [ ! -d "$(BUILD_DIR)" ] || find "$(BUILD_DIR)" -mindepth 1 -delete
	CHECK_VIVADO    = command -v $(XVLOG) >/dev/null 2>&1 || { echo "Error: Vivado ($(XVLOG)) not found in PATH. Run 'source .../settings64.sh' first."; exit 1; }
	CHECK_PYTHON    = command -v $(PYTHON) >/dev/null 2>&1 || { echo "Error: Python ($(PYTHON)) not found in PATH."; exit 1; }
	XVLOG_CMD       = $(XVLOG)
	XELAB_CMD       = $(XELAB)
	XSIM_CMD        = $(XSIM)
	XSIM_TEST_ARGS  = -testplusarg "UVM_TESTNAME=$(UVM_TEST)" -testplusarg "UVM_VERBOSITY=$(UVM_VERBOSITY)"
	LAUNCH_WAVES    = $(XSIM) --gui $(DUT_SNAPSHOT).wdb &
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

check-python:
	@$(CHECK_PYTHON)

uvm: check-vivado
ifeq ($(MSYS_UNSUPPORTED_ARGS),1)
	@echo "Error: Git Bash/MSYS cannot pass UVM_VERBOSITY or *_TICKS overrides through Vivado .bat wrappers."
	@echo "       Run with defaults in Git Bash, or run overrides from PowerShell, CMD, or Vivado Tcl Shell."
	@exit 1
endif
	@$(call mkdir_p,$(UVM_WORK_DIR))
	$(GEN_SHAPE)
	@echo -d UVM_TEST=$(UVM_TEST) > "$(UVM_WORK_DIR)/$(UVM_TEST_ARGS_FILE)"
	cd "$(UVM_WORK_DIR)" && $(XVLOG_CMD) -f $(UVM_TEST_ARGS_FILE) $(XVLOG_FLAGS) $(UVM_RTL_SOURCES_ABS) $(UVM_SOURCES_ABS)
	cd "$(UVM_WORK_DIR)" && $(XELAB_CMD) $(XELAB_FLAGS)
	cd "$(UVM_WORK_DIR)" && $(XSIM_CMD) $(DUT_SNAPSHOT) $(XSIM_RUN_FLAGS) $(XSIM_TEST_ARGS)

uvm-waves: check-vivado
	cd "$(UVM_WORK_DIR)" && $(LAUNCH_WAVES)

pointcloud: check-python
	$(PYTHON) "$(PY_DIR)/virtual_receiver.py" $(RX_FLAGS)
ifeq ($(PLOT),1)
	$(PYTHON) "$(PY_DIR)/pointcloud_viewer.py" $(VIS_FLAGS)
endif

uvm-cloud: uvm pointcloud

# Author the depth map only (delay_ctrl DUT). Independent of a UVM run.
shape: check-python
	@$(call mkdir_p,$(UVM_WORK_DIR))
	$(SHAPE_CMD)

clean:
	@$(CLEAN)

help:
	@echo "=== Sanity Tests (Icarus Verilog) ==="
	@echo "  make sanity"
	@echo "  make TEST=../tests/sanity/other/other_tb.sv sanity"
	@echo "  make RTL_FILES='../src/rtl/ping_pong/ping_pong_ctrl.sv' sanity"
	@echo "  make DEFINES='-DFAST_SIM=1' sanity"
	@echo ""
	@echo "=== UVM Tests (Vivado XSim) -- DUT is REQUIRED ==="
	@echo "  DUT=ping_pong  -> ping_pong_ctrl   (default test: vlp16_10cyc_test)"
	@echo "  DUT=delay_ctrl -> LUT depth map    (default test: vlp16_50cyc_test)"
	@echo "  make uvm DUT=delay_ctrl"
	@echo "  make uvm DUT=ping_pong UVM_TEST=vlp16_50cyc_test DELAY_TICKS=650"
	@echo "  make uvm DUT=delay_ctrl UVM_VERBOSITY=UVM_HIGH"
	@echo "  make uvm DUT=ping_pong USE_UNISIMS=1  (glbl + unisims_ver for MMCM/ODELAYE2)"
	@echo "  make uvm-waves DUT=delay_ctrl         (open waveform .wdb in XSim GUI)"
	@echo ""
	@echo "=== Virtual LiDAR Point Cloud & VeloView PCAP (Python) ==="
	@echo "  make uvm-cloud DUT=delay_ctrl"
	@echo "  make uvm-cloud DUT=delay_ctrl SHAPE_OBJECT=wall SHAPE_RANGE=15.0"
	@echo "  make uvm-cloud DUT=ping_pong BG_WALL_M=30.0"
	@echo "  make pointcloud SPOOFER_DIST=10.0 BG_WALL_M=30.0  (re-render last trace)"
	@echo "  make pointcloud PLOT=0   (generate .pcd/.csv/.pcap without matplotlib)"
	@echo "  make pointcloud SHOW_PLOT=0  (save PNG without opening GUI window)"
	@echo "  make pointcloud STREAM_UDP=1 (stream live VLP-16 packets to 127.0.0.1:2368)"
	@echo ""
	@echo "=== Depth Map Authoring (delay_ctrl DUT) ==="
	@echo "  make shape                   (write behav/uvm/shape_lut.mem only)"
	@echo "  make shape SHAPE_OBJECT=slab SHAPE_RANGE=8.0 SHAPE_CYCLES=50"
	@echo ""
	@echo "=== Maintenance ==="
	@echo "  make clean               (wipe behav/ contents while keeping the folder)"