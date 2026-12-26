# make test                       - directed + random tests vs golden ISS (RTL in iverilog)
# make run T=tests/06_fibonacci.s - run one program, print registers/perf
# make wave T=docs/hazard_demo.s  - VCD (build/wave.vcd) + SVG waveform (docs/waveform.svg)
# make diagram                    - pipeline diagram SVG (docs/pipeline_hazards.svg)
# make synth                      - Yosys synthesis for Xilinx 7-series (resource report)
# make formal                     - SymbiYosys proofs of hazard, forwarding, register file, divider
# make isa RISCV_TESTS=<dir>      - official riscv-tests (needs riscv64-elf-gcc or riscv64-unknown-elf-gcc)
# make mutate                     - prove the tests catch broken hazard logic
SRCS = $(wildcard rtl/*.v) tb/tb_riscv.v
T ?= tests/06_fibonacci.s

test:
	python3 sw/run_tests.py 300
build/sim: $(SRCS)
	@mkdir -p build
	iverilog -g2012 -Wall -Wno-timescale -o build/sim $(SRCS)
test-fetch:
	python3 sw/run_fetch.py
test-icache:
	@mkdir -p build
	iverilog -g2012 -o build/sim_axi rtl/axi_master.v rtl/axi_mem.v tb/axi_stall.v tb/tb_axi.v && vvp build/sim_axi +ierr=40 | grep PASS
	iverilog -g2012 -o build/sim_cacheunit rtl/icache.v rtl/axi_master.v rtl/axi_mem.v tb/axi_stall.v tb/tb_icache.v && vvp build/sim_cacheunit | grep PASS
	python3 sw/run_icache.py
test-dcache:
	@mkdir -p build
	iverilog -g2012 -o build/sim_dcunit rtl/dcache.v rtl/axi_master.v rtl/axi_mem.v tb/axi_stall.v tb/tb_dcache.v && vvp build/sim_dcunit | grep PASS
	python3 sw/run_dcache.py
test-soc:
	python3 sw/run_soc.py
compare-caches:
	python3 sw/compare_caches.py
run: build/sim
	python3 sw/asm.py $(T) build/prog.hex && vvp build/sim +hex=build/prog.hex | grep -v WARNING
wave: build/sim
	python3 sw/asm.py $(T) build/prog.hex && vvp build/sim +hex=build/prog.hex +vcd >/dev/null
	python3 sw/vcd2svg.py build/wave.vcd docs/waveform.svg 0 40
	@echo "wrote docs/waveform.svg; open build/wave.vcd in GTKWave for the full trace"
diagram: build/sim
	python3 sw/pipeline_diagram.py docs/hazard_demo.s docs/pipeline_hazards.svg 0 200
synth:
	sw/synth.sh
mutate:
	sw/mutation_check.sh
isa:
	python3 sw/run_isa.py $(RISCV_TESTS)
formal:
	cd formal && for t in forwarding hazard regfile div axi_master cache_arbiter; do sby -f $$t.sby || exit 1; done
clean:
	rm -rf build/*
.PHONY: test run wave diagram synth mutate formal isa clean
