PYTHON   ?= python3
IVERILOG ?= iverilog
VVP      ?= vvp
SEED     ?= 12345

CORE_RTL := $(wildcard rtl/aead/*.v rtl/chacha20/*.v rtl/poly1305/*.v)
AXI_RTL  := $(wildcard soc/kv260/rtl/*.v)
AVM_RTL  := $(wildcard soc/de-10s/rtl/*.v)

.PHONY: help sim vectors sim-axi sim-avalon sim-all vivado-project vivado-check check-docs report clean

help:
	@echo "make sim         - run core RFC testbench (100 cases)"
	@echo "make vectors     - generate Verilog/C RFC vector headers"
	@echo "make sim-axi     - simulate KV260 AXI4 DMA wrapper"
	@echo "make sim-avalon  - simulate DE10-Standard Avalon-MM DMA wrapper"
	@echo "make sim-all     - run core, AXI4, and Avalon-MM simulations"
	@echo "make vivado-project - create the core XSim project (Vivado 2025.2)"
	@echo "make vivado-check   - run AXI Protocol Checker (Vivado 2025.2)"
	@echo "make check-docs  - compare README results with report tables"
	@echo "make report      - compile docs/report/main.pdf"
	@echo "make clean       - remove generated temporary files"

sim:
	$(PYTHON) -B scripts/sim.py

vectors:
	$(PYTHON) -B scripts/sim.py vectors

.PHONY: check-seed
check-seed: export SEED := $(SEED)
check-seed:
	@awk 'BEGIN { s=ENVIRON["SEED"]; exit !(s ~ /^[0-9]+$$/ && s+0 > 0 && s+0 <= 4294967295) }' || \
		{ echo 'SEED must be an integer from 1 to 4294967295' >&2; exit 1; }

# $finish can return zero even when the wrapper reports FAIL.
define run_wrapper
	@log=$$($(VVP) -n $(1) +seed=$(SEED) 2>&1); status=$$?; \
	printf '%s\n' "$$log"; \
	test "$$status" -eq 0 && printf '%s\n' "$$log" | \
		awk '/FAIL/ { bad=1 } $$0 == "PASS $(2) cases=$(3)" { passed=1 } END { exit (bad || !passed) }'
endef

sim-axi: check-seed vectors
	mkdir -p build/kv260
	$(IVERILOG) -g2001 -I build/vectors -s tb_axi_wrapper -o build/kv260/axi.vvp \
		$(CORE_RTL) $(AXI_RTL) soc/kv260/dv/tb_axi_wrapper.v
	$(call run_wrapper,build/kv260/axi.vvp,tb_axi_wrapper,30)

sim-avalon: check-seed vectors
	mkdir -p build/de10s
	$(IVERILOG) -g2001 -I build/vectors -s tb_avalon_wrapper -o build/de10s/avalon.vvp \
		$(CORE_RTL) $(AVM_RTL) soc/de-10s/dv/tb_avalon_wrapper.v
	$(call run_wrapper,build/de10s/avalon.vvp,tb_avalon_wrapper,22)

sim-all: sim sim-axi sim-avalon

vivado-project:
	$(PYTHON) -B scripts/sim.py vivado

vivado-check: vectors
	vivado-25 -mode batch -nojournal -nolog -source soc/kv260/build_soc.tcl -tclargs check

check-docs:
	@awk -F ' & ' ' \
	function mhz(value) { sub(/~.*$$/, "", value); sub(/\.00$$/, "", value); return value } \
	function check(row) { if (seen[row] != 1) { print "README mismatch: " row; bad=1 } } \
	NR==FNR { seen[$$0]++; next } \
	/^(KV260|XC7VX485T|XC7V2000T|DE10-S) & / { \
	    split($$8, rate, " "); core[$$1]=1; \
	    check("| " $$1 " | " $$2 " | " $$3 " | " $$6 " | " rate[1] " |") \
	} \
	/^Tần số ràng buộc & / { kv=mhz($$2); de=mhz($$3) } \
	/^65,536 & / { \
	    gsub(/---/, "—"); split($$5, rate, " "); bench++; \
	    check("| KV260 | " kv " | " $$2 " | " $$3 " |"); \
	    check("| DE10-Standard | " de " | " $$4 " | " rate[1] " |") \
	} \
	END { if (length(core)!=4 || bench!=1) { print "Missing or ambiguous report rows"; bad=1 } exit bad }' \
	README.md docs/report/chapters/main/ch3-results.tex

report: check-docs
	cd docs/report && xelatex -interaction=nonstopmode main.tex && bibtex main && \
		xelatex -interaction=nonstopmode main.tex && xelatex -interaction=nonstopmode main.tex

clean:
	rm -rf -- build/sim build/vectors build/gui build/report-check .Xil xsim.dir
	rm -f -- build/kv260/axi.vvp build/de10s/avalon.vvp
	rm -f -- xvlog.pb xelab.pb xsim.pb xvlog.log xelab.log xsim.log xsim.jou vivado.log vivado.jou
	rm -f -- $(addprefix docs/report/main.,aux bbl blg fdb_latexmk fls lof log lot out toc xdv)
	@if test -d build/archive; then \
		find build/archive -type d \( -name db -o -name incremental_db \) -prune -exec rm -rf -- {} +; \
	fi
