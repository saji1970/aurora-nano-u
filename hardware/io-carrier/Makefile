# Aurora glasses POC I/O carrier: KiCad project generated from design.py.
#
#   make            schematic + placed PCB + DSN for the autorouter
#   make route      autoroute with Freerouting (needs Java 25+), then import
#   make fab        ERC, DRC, Gerbers, drill, BOM, placement, PDFs, 3D render
#
# KiCad 10 on macOS:  brew install --cask kicad
# Java 25+:           brew install openjdk
# Freerouting:        https://github.com/freerouting/freerouting/releases

KICAD_APP ?= /Applications/KiCad/KiCad.app/Contents
KPY       ?= $(KICAD_APP)/Frameworks/Python.framework/Versions/Current/bin/python3
CLI       ?= $(KICAD_APP)/MacOS/kicad-cli
JAVA      ?= /opt/homebrew/opt/openjdk/bin/java
FREEROUTING ?= $(HOME)/.local/share/freerouting/freerouting-2.6.0.jar
PASSES    ?= 100

P   = kicad/aurora_io_carrier

.PHONY: all route import fab

all:
	$(KPY) build.py all

route:
	$(JAVA) -jar $(FREEROUTING) -de $(P).dsn -do $(P).ses -mp $(PASSES) --gui.enabled=false
	$(KPY) build.py import

import:
	$(KPY) build.py import

fab:
	mkdir -p fab/gerbers
	$(CLI) sch erc -o fab/erc.rpt $(P).kicad_sch
	$(CLI) pcb drc --schematic-parity -o fab/drc.rpt $(P).kicad_pcb
	$(CLI) pcb export gerbers --layers F.Cu,B.Cu,F.Paste,B.Paste,F.SilkS,B.SilkS,F.Mask,B.Mask,Edge.Cuts \
	    --subtract-soldermask -o fab/gerbers/ $(P).kicad_pcb
	$(CLI) pcb export drill --format excellon --excellon-separate-th --generate-map --map-format gerberx2 \
	    -o fab/gerbers/ $(P).kicad_pcb
	cd fab && zip -jqFS aurora_io_carrier_gerbers.zip gerbers/*
	$(CLI) pcb export pos --format csv --units mm --side both -o fab/aurora_io_carrier_pos.csv $(P).kicad_pcb
	$(CLI) sch export bom --fields 'Reference,Value,Footprint,MPN,$${QUANTITY}' --labels 'Refs,Value,Footprint,MPN,Qty' \
	    --group-by Value,Footprint,MPN -o fab/aurora_io_carrier_bom.csv $(P).kicad_sch
	$(CLI) sch export pdf -o fab/aurora_io_carrier_schematic.pdf $(P).kicad_sch
	$(CLI) pcb render --side top --width 1600 --height 700 --quality high -o fab/render_top.png $(P).kicad_pcb
	$(CLI) pcb render --side bottom --width 1600 --height 700 --quality high -o fab/render_bottom.png $(P).kicad_pcb
