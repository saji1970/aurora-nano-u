# Aurora G1, revision 1

A Raspberry Pi style RISC-V computer chip: a 64-bit core that runs standard
Linux, with our own memory system, display, camera, AI engine and I/O around
it, a separate 5G modem, and our own Linux-based Aurora OS. No Android and no
Qualcomm parts. [docs/architecture.md](docs/architecture.md) has the decisions,
the memory map and what is still missing. [docs/package.md](docs/package.md) has the package and pin map for the board. [docs/layout.md](docs/layout.md) has the layout in 130 nm: size, speed, price, checks. [docs/secure-boot.md](docs/secure-boot.md) says how the chip makes sure that the software is ours.

**Status: works in simulation (Verilator). A first 130 nm layout was drawn completely, but four memories of the processor are missing from it, so it would not start Linux ([layout.md](docs/layout.md)); a corrected one is in progress. It has not run on an FPGA board, and nothing has been manufactured.**

```
make test      # self test of every block, no OS (about 1 minute)
make chip-test # the same, on the whole chip with its pads, driven at the pins
make boot-test # signed, forged and damaged software, and RAM delay settings (about 10 minutes)
make unit-test # power-on reset, hash and memory self test alone
make panel-test # the serial display port with 3,000 random settings
make jtag-test # stop, inspect and load the chip through its debug port (OpenOCD, GDB)
make npu2-test # the AI engine on photos, against TensorFlow Lite (PHOTOS=folder)
make pins      # check the pin map against the design
make image-test # the image block against a standard JPEG program
make bootsrc   # the same test, started from built-in storage, then from the SD card
make linux     # build OpenSBI, Linux 6.12, the drivers and the Aurora OS user space
make boot      # power on, start Aurora OS from built-in storage, talk to it (see docs/boot-log.txt)
make person-boot # Aurora OS answers "is there a person in view?" for photos
make emulator  # Aurora OS for QEMU, to try it at normal speed (after make linux)
make fpga-size # logic size on a Xilinx 7-series FPGA (Yosys)
```

Tools on Ubuntu 24.04: `verilator clang pkg-config libslirp-dev gcc-riscv64-unknown-elf gcc-riscv64-linux-gnu
device-tree-compiler flex bison bc libssl-dev libelf-dev python3-pil fonts-dejavu-core e2fsprogs openocd gdb-multiarch`.
The first `make` downloads CVA6 and the USB host at pinned commits; `make linux` downloads
OpenSBI, Linux and BusyBox.

| Directory | Contents |
| --- | --- |
| `rtl/` and `../npu2/rtl` | the chip: `g1r1_chip.sv` is the whole chip with its pads, `aurora_g1r1_soc.sv` the design inside; NPU, audio, CLINT, system control and bus decoder are shared with revision 0 in `../rtl` |
| `sim/` | test bench with pin-level models of the RAM chips and the displays, and models of built-in storage, SD card, modem (serial and USB) and camera |
| `sw/bootrom`, `sw/baremetal` | boot ROM and self test |
| `sw/linux` | device tree, kernel configuration, drivers for projector, camera, image block, built-in storage and both AI engines |
| `sw/os` | Aurora OS: init, assistant, HUD, modem, network, camera and NPU code |
| `lang/` | the small language model that understands free wording: training, tests, results |
| `speech/` | speech recognition: the model, how it was made, results; in the emulator for now |
| `sw/apps/`, `docs/app-conversation.md` | example apps, and how to make one that takes part in the conversation |
| `sw/emulator` | Aurora OS on an ordinary computer: QEMU stands in for the chip, software for our own blocks |
| `tools/command_centre.py` | a very small command centre to try the data link; `make boot` starts it |
| `syn/` | FPGA size |

The camera scene, the phone network, the storage chip and the SD card in the
test bench are models. "find red" looks for a colour with hand-set weights on the NPU; it is not
a trained detector. "is there a person in view?" is one, trained on COCO photos: see [NPU2](../npu2).

## What a session looks like

[docs/boot-log.txt](docs/boot-log.txt) is a complete `make boot`: power on, start
from built-in storage, typed lines and button presses, clean power off (recorded before the NPU2 went in). It took
456 million clocks, which is about 9.5 seconds on the 48 MHz chip and two to three hours in simulation. With
the ideal memory used before the RAM controller it was 284 million.
These screens were read back from the chip's display output:

| | |
| --- | --- |
| ![start-up](docs/img/start-up.png) | ![status](docs/img/status.png) |
| ![find red](docs/img/find-red.png) | ![text sent](docs/img/text-sent.png) |
| ![mobile data](docs/img/mobile-data.png) | ![answer from the command centre](docs/img/command-centre.png) |

The photo as the command centre received it, over the chip's USB port:

![photo received](docs/img/photo-received.jpg)

Known limits:

- The simulated modem reaches this computer through a simulated network. There is
  no radio, and the link to the command centre is not encrypted.
- The box from "find red" follows a grid of 20 x 20 pixel tiles, so it is coarse.
