# Repository guidance

## Scope

This guidance applies to `feat/aead-4variants-kiss-dma`. This branch implements
ChaCha20-Poly1305 in Verilog-2001 for the Kria KV260 (`xck26-sfvc784-2LV-c`).
The design carries packet data over 128-bit AXI4-Stream through DMA and uses
32-bit AXI4-Lite for control. Both core variants use zero BRAM and zero URAM:

- `aead_top_dsp` (`dsp`) uses 40 DSP48E2 primitives.
- `aead_top_nodsp` (`nodsp`) uses zero DSPs.

`main` owns the legacy native/AXI4-Lite MMIO baseline. Do not change `main`
from this branch or carry the AXI4-Stream/DMA-specific changes into it.

## Contracts and layout

- Keep production HDL in the four KISS directories `rtl/{aead,chacha20,poly1305,top}/`.
  Testbenches mirror them in `dv/{aead,chacha20,poly1305,top,common}/`, with
  simulation-only Xilinx primitive models under `dv/common/`.
- Before changing a block, read `README.md`, the relevant specification under
  `docs/architecture/`, its RTL, and its testbench. Start with
  `docs/architecture/core_specification.md` for the core and
  `docs/architecture/kv260_dma.md` for the board design. Preserve packet
  framing, byte order, backpressure behavior, register semantics, and cycle counts.
- Use `dv/README.md` for regression, `script/README.md` for tools,
  `vivado/README.md` for implementation, and `software/README.md` for the host.
  The root `Makefile` is the entry point: `make help` lists `sim`, `ooc`,
  `bitstream`, `host`, `verify-refs`, `clean`, and `distclean`.
- `make sim` runs the unit benches and both DMA variants through
  `script/run_sim.py`. Its fixtures in `dv/vectors/dma_suite/` are separate
  from the manual `dv/vectors/suite/` fixtures used by `script/aead.py`
  and `script/genvec.py`. After RTL changes, require the benches to PASS and
  retain their cycle and handshake checks.
- `make host` builds `software/aead_dma.c` into `build/aead_dma` without `sudo`.
  `make verify-refs` checks the hashes of the five PDFs in `docs/references/`
  against `docs/reference-checksums.sha256`. The bibliography is in
  `docs/references.md`.

## RTL style

- Use four spaces for indentation. Group ports, declarations, and instance connections by function, with a blank line between groups.
- Within each functional interface group, order ports by descending bus width: wider buses first, narrower buses next, then scalar signals. Keep clock/reset as the first group, preserve group boundaries and retain the relative order of equal-width ports. Apply the same ordering to named instance connections within each group; use named connections when changing declaration order.
- Align declaration widths, assignment operators, FSM constants, and named instance ports within related groups. Write connections as `.port (signal)`.
- Use explicit `begin`/`end` for control branches, and put `else` on its own line. Short combinational `case` assignments may stay on one line.
- Keep the `i_`/`o_`, `r_`/`w_`, `LP_`/`ST_`, and `f_` naming conventions. Use Verilog-2001 `wire`/`reg`, `always @(*)`, and `always @(posedge i_clk)`. Keep production RTL in `.v` files and first-party testbenches in Verilog-2001; do not introduce SystemVerilog-only syntax. Preserve published AXI signal names when editing wrappers.
- Use `assign` for simple wiring and arithmetic. Use `always @(*)` for muxes and byte loops; give combinational outputs defaults before selecting cases.
- Keep byte masks, encoding, and fixed wiring in the owning module. Use a small function when the same operation is reused. Create a module when it owns an independently meaningful datapath or protocol.
- Write ChaCha20 word maps as explicit rows in ascending word arrays. Each QR input row contains `{a, b, c, d}`; each output row restores the state matrix. Preserve those rows when formatting.
- `cc20_round` uses `i_valid`/`o_valid`; pipeline validity and column/diagonal mode through the two QR stages together. It accepts one independent round input per clock.
- Number QR intermediate signals by algorithm step 1..4. Show fixed rotations as bit concatenations.
- Keep FSM state names descriptive and datapath expressions visible near their registers. Comments should explain word order, arithmetic bounds, cycle boundaries, or handshake decisions.
- For a style cleanup, preserve ports, state encodings, reset behavior, handshake timing, register stages, and cycle counts.

## Vivado and KV260 validation

- Run Vivado headless in batch mode with `DISPLAY` unset and the default
  Vivado license configuration. Report license failures as blockers.
- `make ooc` runs `script/run_vivado_kv260.py`, which invokes
  `vivado/vivado_ooc_impl.tcl`. Normal runs write `build/vivado_ooc/results.csv`.
  Use `make ooc OOC_ARGS=--publish` to update the tracked
  `docs/benchmarks/results.csv`. Publication requires both `dsp` and `nodsp`
  results with WNS and WHS each at least zero, DSP counts of 40 and 0
  respectively, and zero RAMB36, RAMB18, and URAM for both. Result selection
  retains the +0.050 ns setup margin and the 300 MHz DSP target gate.
- `make bitstream` invokes `vivado/kv260_dma_bd.tcl` to generate the DSP board
  project under `build/` and build the bitstream. The default clock is
  250 MHz and the Tcl permits at most 300 MHz. Use `MHZ` to select the target.
  Resource and frequency claims require fresh routed reports. Simulation and
  out-of-context timing do not establish board timing.
- Before board testing, verify that the measured `fclk0` is no higher than the
  frequency at which the loaded bitstream closed setup and hold timing. Check
  the actual clock rate, since divider rounding can exceed the requested rate.
  Require the RFC 8439 encryption, decryption, and tamper checks to pass before
  measuring throughput.

## Documentation

Maintain user-facing documentation on this branch in Vietnamese: `README.md`,
`docs/`, `dv/README.md`, `script/README.md`, `software/README.md`, and
`vivado/README.md`. Follow `blader/humanizer` v3.0. Do not use em dashes or en
dashes in prose. Keep `AGENTS.md` in English.

Document ports, clock/reset behavior, FSM transitions, timing, and verification
requirements from RTL and testbench evidence. Keep editable diagrams and SVG
previews under `docs/figures/`; match the hierarchy and transition conditions to
the RTL. Distinguish internal handshakes from AXI4-Lite control and AXI4-Stream
data. Update affected contracts and diagrams when behavior changes.

## Generated output and cleanup

Keep generated logs, caches, simulation output, and implementation products
untracked. Keep source, fixtures, specifications, and reference papers. Do not
add report archives or measurement bundles unless requested.

Close Vivado before cleanup. Use `make clean DRY_RUN=1` to preview transient
cleanup and `make clean` to apply it. `make distclean` also removes rebuildable
implementation products, including `build/`; preview it first with
`make distclean DRY_RUN=1`. Preserve tracked files, vectors/captures, `.venv/`,
and separately exported `artifacts/`. Never use broad `git clean` commands.
