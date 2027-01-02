# The delay cells of the RAM bus are there for their delay, and the placement starts with removing buffers
set n 0
foreach i [[ord::get_db_block] getInsts] { if {[string match HB4xp67* [[$i getMaster] getName]]} { $i setDoNotTouch 1; incr n } }
if {$n != 62} { error "RAM bus: $n delay cells instead of 62" }
