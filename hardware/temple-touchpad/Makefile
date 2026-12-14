# Aurora right-temple touchpad: KiCad project generated from design.py.
#
#   make            schematic + placed PCB + DSN for the autorouter
#   make route      autoroute with Freerouting 2.6 (needs Java 25+), then import
#   make fab        ERC, DRC, Gerbers, drill, BOM, placement, PDF, 3D renders, JLCPCB files
#
# KiCad 10 on macOS:  brew install --cask kicad
# Java 25+:           brew install openjdk
# Freerouting:        https://github.com/freerouting/freerouting/releases
#
# On Linux without KiCad, the kicad/kicad:10.0 Docker image works:
#   make KPY="./run.sh python3" CLI="./run.sh kicad-cli"

KICAD_APP ?= /Applications/KiCad/KiCad.app/Contents
KPY       ?= $(KICAD_APP)/Frameworks/Python.framework/Versions/Current/bin/python3
CLI       ?= $(KICAD_APP)/MacOS/kicad-cli
JAVA      ?= /opt/homebrew/opt/openjdk/bin/java
FREEROUTING ?= $(HOME)/.local/share/freerouting/freerouting-2.6.0.jar
PASSES    ?= 100

N   = aurora_temple_touchpad
P   = kicad/$(N)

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
	$(CLI) pcb export gerbers --layers F.Cu,B.Cu,F.Paste,B.Paste,F.SilkS,B.SilkS,F.Mask,B.Mask,Edge.Cuts,User.1 \
	    --subtract-soldermask -o fab/gerbers/ $(P).kicad_pcb
	$(CLI) pcb export drill --format excellon --excellon-separate-th --generate-map --map-format gerberx2 \
	    -o fab/gerbers/ $(P).kicad_pcb
	cd fab && zip -jqFS $(N)_gerbers.zip gerbers/*
	$(CLI) pcb export pos --format csv --units mm --side both -o fab/$(N)_pos.csv $(P).kicad_pcb
	$(CLI) sch export bom --fields 'Reference,Value,Footprint,MPN,$${DNP},$${QUANTITY}' \
	    --labels 'Refs,Value,Footprint,MPN,DNP,Qty' \
	    --group-by Value,Footprint,MPN -o fab/$(N)_bom.csv $(P).kicad_sch
	$(CLI) sch export pdf -o fab/$(N)_schematic.pdf $(P).kicad_sch
	$(KPY) build.py render_copy
	$(CLI) pcb export svg --layers F.Cu,Edge.Cuts --page-size-mode 2 --exclude-drawing-sheet -o fab/copper_top.svg $(P).kicad_pcb
	$(CLI) pcb export svg --layers B.Cu,Edge.Cuts --page-size-mode 2 --exclude-drawing-sheet -o fab/copper_bottom.svg $(P).kicad_pcb
	$(CLI) pcb render --side bottom --width 2400 --height 560 --quality high --zoom 3.6 -o fab/render_bottom.png kicad/render_copy.kicad_pcb
	$(CLI) pcb render --side bottom --width 1800 --height 900 --quality high --zoom 1.5 --rotate '-40,0,15' \
	    -o fab/render_iso.png kicad/render_copy.kicad_pcb
	rm -f kicad/render_copy.kicad_pcb kicad/render_copy.kicad_pro
	python3 jlc.py
