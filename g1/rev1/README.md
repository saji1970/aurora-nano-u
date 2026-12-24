# Aurora G1, revision 1

A Raspberry Pi style RISC-V computer chip: a 64-bit core that runs standard
Linux, with our own memory system, display, camera, AI engine and I/O around
it, a separate 5G modem, and our own Linux-based Aurora OS. No Android and no
Qualcomm parts. [docs/architecture.md](docs/architecture.md) has the decisions,
the memory map and what is still missing. [docs/package.md](docs/package.md) has the package and pin map for the board.

**Status: works in simulation (Verilator). It has not run on an FPGA board and is not a finished chip layout.**

```
make test      # self test of every block, no OS (about 1 minute)
make pins      # check the pin map against the design
make bootsrc   # the same test, started from built-in storage, then from the SD card
make linux     # build OpenSBI, Linux 6.12, the drivers and the Aurora OS user space
make boot      # power on, start Aurora OS from built-in storage, talk to it (see docs/boot-log.txt)
make fpga-size # logic size on a Xilinx 7-series FPGA (Yosys)
```

Tools on Ubuntu 24.04: `verilator clang pkg-config libslirp-dev gcc-riscv64-unknown-elf gcc-riscv64-linux-gnu
device-tree-compiler flex bison bc libssl-dev libelf-dev python3-pil fonts-dejavu-core e2fsprogs`.
The first `make` downloads CVA6 and the USB host at pinned commits; `make linux` downloads
OpenSBI, Linux and BusyBox.

| Directory | Contents |
| --- | --- |
| `rtl/` | the chip: `aurora_g1r1_soc.sv` is the top; NPU, audio, CLINT, system control and bus decoder are shared with revision 0 in `../rtl` |
| `sim/` | test bench with models of DRAM, built-in storage, SD card, 5G modem (serial and USB), camera and screen |
| `sw/bootrom`, `sw/baremetal` | boot ROM and self test |
| `sw/linux` | device tree, kernel configuration, drivers for display, camera, built-in storage and NPU |
| `sw/os` | Aurora OS: init, assistant, HUD, modem, network, camera and NPU code |
| `tools/command_centre.py` | a very small command centre to try the data link; `make boot` starts it |
| `syn/` | FPGA size |

The camera scene, the phone network, the storage chip and the SD card in the
test bench are models. "find red" looks for a colour with hand-set weights on the NPU; it is not
a trained detector.

## What a session looks like

[docs/boot-log.txt](docs/boot-log.txt) is a complete `make boot`: power on, start
from built-in storage, fifteen typed lines, clean power off. It took
1 hour 46 minutes for 284 million clocks, which is under 6 seconds on a 50 MHz chip.
These screens were read back from the chip's display output:

| | |
| --- | --- |
| ![start-up](docs/img/start-up.png) | ![status](docs/img/status.png) |
| ![find red](docs/img/find-red.png) | ![text sent](docs/img/text-sent.png) |
| ![mobile data](docs/img/mobile-data.png) | ![answer from the command centre](docs/img/command-centre.png) |

The photo as the command centre received it, over the chip's USB port:

![photo received](docs/img/photo-received.png)

Known limits:

- The simulated modem reaches this computer through a simulated network. There is
  no radio, and the link to the command centre is not encrypted.
- The box from "find red" follows a grid of 20 x 20 pixel tiles, so it is coarse.
