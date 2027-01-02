# reads ASAP7's library files and our memory stand-ins for CORNER = slow (0.63 V, 100 C), typ (0.70 V, 25 C) or
# fast (0.77 V, 25 C), then the stage's database and constraints
set c $::env(CORNER); set s [dict get {slow SS typ TT fast FF} $c]; set d $::env(P)/lib/NLDM
foreach l {AO_RVT_%_nldm_211120.lib.gz INVBUF_RVT_%_nldm_220122.lib.gz OA_RVT_%_nldm_211120.lib.gz SIMPLE_RVT_%_nldm_211120.lib.gz SEQ_RVT_%_nldm_220123.lib} {
    read_liberty $d/asap7sc7p5t_[string map [list % $s] $l]
}
foreach l [glob $::env(REV1)/build/layout7/*_$c.lib] { read_liberty $l }
read_db $::env(ODB)
read_sdc [file rootname $::env(ODB)].sdc
source $::env(P)/setRC.tcl
