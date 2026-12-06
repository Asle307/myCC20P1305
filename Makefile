.DEFAULT_GOAL := help

REPO_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
PYTHON ?= $(if $(wildcard $(REPO_DIR).venv/bin/python3),$(REPO_DIR).venv/bin/python3,python3)
DRY_RUN ?= 0
MHZ ?= 250
OOC_ARGS ?=
ifeq ($(origin CC),default)
CC := gcc
endif
CC ?= gcc
CFLAGS ?= -O2 -Wall -Wextra
CLEAN_PREVIEW := $(if $(filter 1,$(DRY_RUN)),--dry-run,)

.PHONY: help sim ooc bitstream host verify-refs clean distclean

help:
	@printf '%s\n' \
	  'make help                   List available targets.' \
	  'make sim                    Run the unit and DMA simulations.' \
	  'make ooc [OOC_ARGS="..."]    Route the KV260 cores out of context.' \
	  'make bitstream [MHZ=250]    Build the KV260 DMA bitstream.' \
	  'make host                   Build build/aead_dma.' \
	  'make verify-refs            Verify the five reference PDF checksums.' \
	  'make clean [DRY_RUN=1]      Remove transient Vivado/simulation output.' \
	  'make distclean [DRY_RUN=1]  Also remove rebuildable output under build/.'

sim:
	$(PYTHON) "$(REPO_DIR)script/run_sim.py"

ooc:
	unset DISPLAY && $(PYTHON) "$(REPO_DIR)script/run_vivado_kv260.py" $(OOC_ARGS)

bitstream:
	mkdir -p "$(REPO_DIR)build/kv260_impl"
	unset DISPLAY && vivado -mode batch -nojournal -log "$(REPO_DIR)build/kv260_impl/vivado_$(MHZ).log" -source "$(REPO_DIR)vivado/kv260_dma_bd.tcl" -tclargs impl $(MHZ)

host:
	mkdir -p "$(REPO_DIR)build"
	$(CC) $(CFLAGS) "$(REPO_DIR)software/aead_dma.c" -o "$(REPO_DIR)build/aead_dma"

verify-refs:
	(cd "$(REPO_DIR)docs" && sha256sum -c reference-checksums.sha256)

clean:
	@$(PYTHON) "$(REPO_DIR)script/clean.py" --mode clean $(CLEAN_PREVIEW)

distclean:
	@$(PYTHON) "$(REPO_DIR)script/clean.py" --mode distclean $(CLEAN_PREVIEW)
