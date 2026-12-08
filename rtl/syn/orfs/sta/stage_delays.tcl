# Per-stage delay of a routed pipelined lane: for each register group (the
# registers that end a stage), clock period minus worst setup slack.
# Env: RUN (run dir), PLAT (nangate45|asap7), LIBC (asap7 libraries: FF|TT|SS).
set run $::env(RUN)
set plat $::env(PLAT)
set pdir /OpenROAD-flow-scripts/flow/platforms/$plat
if {$plat eq "nangate45"} {
  read_liberty $pdir/lib/NangateOpenCellLibrary_typical.lib
} else {
  foreach f [glob $pdir/lib/NLDM/asap7sc7p5t_*VT_$::env(LIBC)_*.lib*] { read_liberty $f }
}
set base [glob $run/results/$plat/*/base]
read_db $base/6_final.odb
read_spef $base/6_final.spef
read_sdc $base/6_final.sdc
set period [get_property [get_clocks *] period]
# Expected stage-ending register groups; a design that lacks one is reported,
# not silently skipped (p2: product, sum; p3: product, partial sums, sum).
set found {}
foreach grp {p ps part sum_out} {
  set pins {}
  foreach pin [all_registers -data_pins] {
    if {[regexp "^${grp}\\\[" [get_full_name $pin]]} { lappend pins $pin }
  }
  if {[llength $pins] == 0} continue
  lappend found $grp
  set worst 1e9
  foreach pin $pins {
    set s [get_property $pin slack_max]
    if {$s ne "INF" && $s < $worst} { set worst $s }
  }
  puts [format "STAGE %s %s %.4f" [file tail $run] $grp [expr {$period - $worst}]]
}
set need [expr {[string match *_p3* [file tail $run]] ? 3 : 2}]
if {[llength $found] != $need || [lsearch $found sum_out] < 0} {
  puts "STAGE_ERROR [file tail $run] found {$found}, expected $need groups"
}
