# Aurora G1, revision 1

A Raspberry Pi style RISC-V computer chip: a 64-bit core that runs standard
Linux, with our own memory system, display, camera, AI engine and I/O around
it, a separate 5G modem, and our own Linux-based Aurora OS. No Android and no
Qualcomm parts. [docs/architecture.md](docs/architecture.md) has the decisions,
the memory map and what is still missing.

**Status: works in simulation (Verilator). It has not run on an FPGA board and is not a finished chip layout.**

```
make test      # self test of every block, no OS (about 1 minute)
make sdboot    # the same test, loaded by the boot ROM from the SD card
make linux     # build OpenSBI, Linux 6.12, the drivers and the Aurora OS user space
make boot      # start Aurora OS and talk to it (see docs/boot-log.txt)
make fpga-size # logic size on a Xilinx 7-series FPGA (Yosys)
```

Tools on Ubuntu 24.04: `verilator clang gcc-riscv64-unknown-elf gcc-riscv64-linux-gnu
device-tree-compiler flex bison bc libssl-dev libelf-dev python3-pil fonts-dejavu-core e2fsprogs`.
The first `make` downloads CVA6 at a pinned commit; `make linux` downloads
OpenSBI, Linux and BusyBox.

| Directory | Contents |
| --- | --- |
| `rtl/` | the chip: `aurora_g1r1_soc.sv` is the top; NPU, audio, CLINT, system control and bus decoder are shared with revision 0 in `../rtl` |
| `sim/` | test bench with models of DRAM, SD card, 5G modem, camera and screen |
| `sw/bootrom`, `sw/baremetal` | boot ROM and self test |
| `sw/linux` | device tree, kernel configuration, drivers for display, camera and NPU |
| `sw/os` | Aurora OS: init, assistant, HUD, modem, camera and NPU code |
| `syn/` | FPGA size |

The camera scene, the phone network and the SD card in the test bench are
models. "find red" looks for a colour with hand-set weights on the NPU; it is not
a trained detector.

## What a session looks like

[docs/boot-log.txt](docs/boot-log.txt) is a complete `make boot`: boot, eleven
typed lines, clean power off. It took 49 minutes for 191 million clocks. These
screens were read back from the chip's display output:

| | |
| --- | --- |
| ![status](docs/img/status.png) | ![find red](docs/img/find-red.png) |
| ![photo](docs/img/photo.png) | ![text sent](docs/img/text-sent.png) |

Known limits of this session:

- OpenSBI and Linux were placed in memory by the test bench. Loading from the SD
  card is tested with the self test only (`make sdboot`), not yet with Linux.
- The 5G state in the top right corner updates only when you ask for "signal".
- The box from "find red" follows a grid of 20 x 20 pixel tiles, so it is coarse.
