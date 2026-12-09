Aurora-Nano-U
=============

Aurora-Nano-U is a small, open-source accelerator for the core operation of language-model
inference: a matrix-vector multiply y = W·x with INT8 or INT4 weights. It is a teaching-scale test
chip of the Aurora-Nano neural processor for smart glasses.

* Technology: IHP SG13G2, digital only (standard cells and sg13g2_io pads)
* Die: 2.0 × 2.0 mm including seal ring; top cell ``aurora_nano_u_chip``
* Supplies: 1.2 V core (VDD/VSS), 3.3 V I/O (IOVDD/IOVSS)
* Clock: 50 MHz target (timing met at slow, typical and fast corners; fmax about 82 MHz)
* Engine: 8 multiply-accumulates per clock, 3-stage pipeline, 32-bit accumulators
* On-chip memory: 1 KB of weights (1,024 INT8 or 2,048 INT4), 64-byte activation vector, 32 results
* Post-processing: rounding right shift, optional ReLU, saturation to INT8
* Host interface: SPI mode 0 (system clock at least 8 × SPI clock)
* License: Apache-2.0

Pads
----

16 pads, 4 per side (pad centres 567, 854, 1141, 1428 µm along each edge):

==========  ==========================================
Side        Pads (left to right / bottom to top)
==========  ==========================================
North       spi_sck, VDD, VSS, spi_cs_n
East        spi_mosi, IOVDD, IOVSS, spi_miso
South       clk, VDD, VSS, rst_n
West        irq_done, IOVDD, IOVSS, busy
==========  ==========================================

SPI commands
------------

* ``0x02 ADDR_H ADDR_L DATA...`` write, address auto-increments
* ``0x0B ADDR_H ADDR_L DUMMY DATA...`` read, address auto-increments

Memory map
----------

==============  ==================================================
Address         Contents
==============  ==================================================
0x0000-0x03FF   weights, 1 KB
0x0800-0x083F   activation vector x, 64 × INT8
0x0C00-0x0C1F   results, 32 × INT8
0x0D00-0x0D7F   results, 32 × INT32 accumulators, little endian
0x0F00          CTRL: bit0 START, bit1 INT4 weights, bit2 ReLU
0x0F01          ROWS 1..32
0x0F02          CHUNKS (columns / 8) 1..8
0x0F03          SHIFT 0..31
0x0F04          STATUS: bit0 BUSY, bit1 DONE (read only)
0x0F05          WBASE, first weight word 0..127
0x0F0F          ID = 0xA5 (read only)
==============  ==================================================

Design data
-----------

* ``design_data/src``: Verilog RTL and the OpenROAD-flow-scripts configuration (config.mk, SDC,
  power grid, seal ring)
* ``design_data/gds``: final GDSII (with seal ring and metal fill)
* ``design_data/reports``: DRC, LVS, static timing, power, area and IR-drop reports
* ``design_data/logs``: flow logs
* ``doc``: pinout, bonding plan (QFN-24) and silicon test plan

Flow: Yosys and OpenROAD (OpenROAD-flow-scripts), KLayout 0.30 with the IHP-Open-PDK DRC and LVS
decks, Icarus Verilog for RTL and gate-level simulation.

Contact: Saji Pillai
