# Aurora G1 SoC

The Aurora glasses SoC, designed from the ground up with no Qualcomm design.

* **Specification**: [docs/aurora-g1-soc-spec.md](docs/aurora-g1-soc-spec.md) covers the 6 nm target, every block
  (own RTL, open RTL or licensed IP), the GPU plan, the NPU, costs and the path to silicon.
* **Platform**: [docs/aurora-g1-platform.md](docs/aurora-g1-platform.md) covers every function the Qualcomm chips give the
  glasses (5G, Wi-Fi/BT, GNSS, audio, power, security...) and whether we design it, license it, or use a non-Qualcomm companion chip.
* **Revision 1 (runs in simulation)**: [rev1/](rev1/README.md), a Raspberry Pi style SoC around the open 64-bit CVA6 core
  with MMU. It boots standard Linux 6.12 and our own Aurora OS (no Android), with display, camera, SD card and a separate
  5G modem. This is where current work happens.
* **NPU2 (runs in simulation)**: [npu2/](npu2/README.md), the next AI engine: 64 multiply-accumulates per clock, runs a
  person detector by itself in 6.4 ms at 50 MHz. A copy of revision 1 with it inside runs Aurora OS in simulation; the chip being laid out does not have it.
* **Design package for a chip partner (5G version)**: [docs/g1-5g/aurora-g1-5g-design-package.md](docs/g1-5g/aurora-g1-5g-design-package.md)
  covers the G1-5G with the modem inside: requirements, blocks, 5G receiver, clocks, power, pins, measured sizes and a request for quote.
* **Revision 0**: our own RV32IMA core (R1), bus, CLINT timer, PLIC interrupt controller, 16550 UART,
  audio (I2S out, PDM microphones), system controller, the Aurora-Nano NPU on the bus, a GPU slot and a DRAM port. It boots
  **Linux 6.8** in Verilator simulation, and Linux user space drives the NPU
  ([boot log](docs/linux-boot-log.txt)).

```
make test      # bare-metal self test (ISA, atomics, traps, interrupts, PLIC, audio, NPU, GPU slot)
make linux     # build Linux 6.8 (RV32, no MMU), /init and the device tree from source
make boot      # boot Linux on the simulated SoC, run the NPU demo, power off
make cell      # 5G receiver: find cells in 3GPP test signals and decode their broadcast message (needs: pip install numpy py3gpp)
make cell-sweep # the same over 100 random cells at five signal levels
make synth     # map the FPGA build to Xilinx 7-series with Yosys
make lint      # Verilator lint
```

Tools: `verilator` (5.x), `gcc-riscv64-unknown-elf`, `device-tree-compiler`, the usual kernel
build tools (`flex bison bc libssl-dev libelf-dev cpio`), and `yosys` for `make synth`.

| Directory | Contents |
| --- | --- |
| `rtl/core` | R1 core, RV32IMA with machine and user mode |
| `rtl/bus` | bus decoder |
| `rtl/periph` | boot ROM, CLINT, PLIC, UART 16550 + serial line, syscon/GPIO, audio |
| `rtl/npu` | Aurora-Nano NPU as a bus slave (engine shared with the test chip in `../rtl`) |
| `rtl/gpu` | GPU slot (stub in rev 0; Vortex for FPGA, licensed GPU for silicon) |
| `rtl/modem` | 5G cell-search receiver and the slot for a licensed RedCap baseband |
| `rtl/mem` | block RAM, simulation DRAM model |
| `rtl/aurora_g1_soc.v` | SoC top |
| `sim` | Verilator harness |
| `sw/bootrom`, `sw/baremetal`, `sw/linux` | boot ROM, self test, Linux config, device tree, `/init` |
| `sw/modem` | 5G receiver firmware (carrier offset, cell identity, channel estimate, polar decoder, MIB) |
| `constraints`, `syn` | timing constraints; logic area and speed with ASAP7 and IHP cells |
| `fpga/arty-a7` | Arty A7-100T top, pins, Vivado script (not yet run on a board) |
