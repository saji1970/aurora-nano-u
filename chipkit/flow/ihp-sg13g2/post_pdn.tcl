# Runs after pdngen (POST_PDN_TCL). Keep standard cells out from under the
# Metal2 power straps: a Metal1 pin under a strap has no Metal2 access left,
# so the router cannot reach it. One hard placement blockage per strap,
# 0.6 um wider than the strap on each side, taken from the straps pdngen
# actually drew (a VDD and a VSS strap in every 60 um pitch).
set block [ord::get_db_block]
set dbu   [$block getDbUnitsPerMicron]
set core  [$block getCoreArea]
set m2    [[$block getTech] findLayer Metal2]
set pad   [expr {int(0.6 * $dbu)}]
set n 0
foreach net [$block getNets] {
  if {[$net getSigType] ne "POWER" && [$net getSigType] ne "GROUND"} { continue }
  foreach sw [$net getSWires] {
    foreach w [$sw getWires] {
      if {[$w isVia] || [$w getTechLayer] ne $m2} { continue }
      if {[$w xMax] - [$w xMin] < 3 * $dbu || [$w yMax] - [$w yMin] < 100 * $dbu} { continue }
      odb::dbBlockage_create $block [expr {[$w xMin] - $pad}] [$core yMin] \
        [expr {[$w xMax] + $pad}] [$core yMax]
      incr n
    }
  }
}
puts "post_pdn: $n placement blockages under Metal2 straps"
