# a picture of a stage: OUT=file.png, WIDTH in pixels (GUI=1 layout7/or.sh layout7/picture.tcl STAGE OUT=...)
read_db $::env(ODB)
gui::set_display_controls "Nets/Power" visible false
gui::set_display_controls "Nets/Ground" visible false
foreach c {"Misc/Instances/Pin Names" "Misc/Instances/Pins" "Misc/Instances/Names"} { catch {gui::set_display_controls $c visible false} }
save_image -width [expr {[info exists ::env(WIDTH)] ? $::env(WIDTH) : 1600}] $::env(OUT)
