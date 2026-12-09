set P /OpenROAD-flow-scripts/flow/platforms/ihp-sg13g2
read_db /out/results/ihp-sg13g2/aurora_nano_u/base/6_final.odb
write_cdl -include_fillers -masters [list $P/cdl/sg13g2_stdcell.cdl $P/cdl/sg13g2_io.cdl /sig/bondpad.cdl] /sig/aurora_nano_u_chip.cdl
exit
