.PHONY: all sanity clean help

# =============================================================================
# Test configuration
# Change these values for a different testbench or simulation run.
# =============================================================================
TEST ?= ../tests/sanity/continuous_fire/fire_cont_tb.sv
TOP ?= $(basename $(notdir $(TEST)))
RTL_FILES ?=

# Tools
IVERILOG ?= iverilog
VVP ?= vvp

# Directory configuration
BUILD_DIR := behav
RTL_DIR := ../src/rtl
RTL_INCLUDE_DIR := ../include

# Optional Icarus Verilog defines passed to the compile command.
# Example: DEFINES=+define+FAST_SIM=1
DEFINES ?=

# Optional Icarus Verilog include directories, separated by spaces.
# Paths may be relative to this sim/ directory.
INCLUDE_DIRS ?= $(RTL_INCLUDE_DIR)

# Derived paths
WORK_DIR := $(BUILD_DIR)/$(TOP)
TARGET := $(WORK_DIR)/$(TOP).vvp

# Source discovery
rwildcard = $(foreach dir,$(wildcard $(1:=/*)),\
	$(call rwildcard,$(dir),$(2)) $(filter $(subst *,%,$(2)),$(dir)))

ifeq ($(strip $(RTL_FILES)),)
	# Default: compile every SystemVerilog RTL source recursively.
	RTL_SOURCES := $(call rwildcard,$(RTL_DIR),*.sv)
else
	# Optional: compile only explicitly listed RTL files.
	RTL_SOURCES := $(RTL_FILES)
endif

INCLUDE_FLAGS := $(foreach dir,$(INCLUDE_DIRS),-I$(dir))
IVERILOG_FLAGS := -g2012 -s $(TOP) $(INCLUDE_FLAGS) $(DEFINES)

# Platform-specific operations
ifeq ($(OS),Windows_NT)
	MKDIR = if not exist $(subst /,\,$(WORK_DIR)) mkdir $(subst /,\,$(WORK_DIR))
	CLEAN = powershell -NoProfile -Command "if (Test-Path -LiteralPath '$(BUILD_DIR)') { Get-ChildItem -LiteralPath '$(BUILD_DIR)' -Force | Remove-Item -Recurse -Force }"
else
	MKDIR = mkdir -p $(WORK_DIR)
	CLEAN = find $(BUILD_DIR) -mindepth 1 -delete
endif

all: sanity

# Targets
sanity:
	@$(MKDIR)
	$(IVERILOG) $(IVERILOG_FLAGS) -o $(TARGET) $(RTL_SOURCES) $(TEST)
	$(VVP) $(TARGET)

clean:
	@$(CLEAN)

help:
	@echo "Run the default test:"
	@echo "  make sanity"
	@echo ""
	@echo "Run a different testbench:"
	@echo "  make TEST=../tests/sanity/other_module/other_tb.sv TOP=other_tb sanity"
	@echo ""
	@echo "Compile only selected RTL files:"
	@echo "  make RTL_FILES='../src/rtl/module/file1.sv ../src/rtl/module/file2.sv' sanity"
	@echo ""
	@echo "Pass preprocessor defines:"
	@echo "  make DEFINES=+define+FAST_SIM sanity"
	@echo ""
	@echo "Add include directories:"
	@echo "  make INCLUDE_DIRS='../include ../src/rtl/module' sanity"
	@echo ""
	@echo "Remove all contents under behav/ while preserving the folder:"
	@echo make clean
