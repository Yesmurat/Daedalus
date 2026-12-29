# Make targets

Every target runs from the repository root.

| Command | What it does | Time |
|---|---|---|
| `make test` | riscv-tests (81) and ours (10: interrupts, an access fault, `fence.i`, reserved encodings, illegal CSR accesses, returns) in Verilator | seconds |
| `make rand-test` | the same from randomized initial state | seconds |
| `make stall-test` | the same with both memories stalling at random | seconds |
| `make cache-test` | the same through caches, in sixteen configurations; then the caches under random traffic | ~10 min |
| `make spike-check` | retirement trace vs. Spike (builds Spike first) | minutes |
| `make arch-test-check` | riscv-arch-test signatures vs. Spike | ~1 min |
| `make formal` | riscv-formal: 218 checks, with single-cycle and with stalling memory | ~30 min |
| `make formal-axi` | proofs of the AXI4 and AXI4-Lite masters, any depth | ~30 s |
| `make mdu-test` | multiplier/divider vs. a C++ model | seconds |
| `make synth` / `synth-test` | Yosys synthesis / riscv-tests on its netlist | ~5 min |
| `make coremark-cache` / `cache-sweep` | CoreMark on the SoC with caches / against cache size and memory latency | ~11 min / not timed at RV64 |
| `make coremark` | CoreMark with single-cycle memory (the pipeline alone) | ~3 min |
| `make dhrystone` / `dhrystone-cache` | Dhrystone 2.1: DMIPS/MHz, with single-cycle memory / with caches | ~10 s |
| `make embench` / `embench-cache` | Embench-IoT 1.0: its 19 programs and the score per MHz | ~15 s / ~35 s |
| `make rtos-test` | the FreeRTOS demo, with single-cycle memory and through the caches | ~10 s |
| `make asic` / `asic-test` | the pipeline: SKY130 RTL to GDSII / riscv-tests on the routed netlist (needs Docker) | under 1 h |
| `make chip-rtl-test` | the tests and FreeRTOS on the chip's RTL (`soc/chip.sv`) | seconds |
| `make chip` / `chip-signoff` / `chip-test` | the chip: its RAM macros (`asic/ram`, if not built yet), then RTL to GDSII / DRC and LVS / the tests and FreeRTOS on the routed netlist (needs Docker) | hours |
| `make -C asic power DESIGN=chip` | the routed chip's power from CoreMark's simulated activity | ~12 min |
