set root_dir [file normalize [file join [file dirname [info script]] ../..]]
set xci [file join $root_dir build_04h3 p4 vivado_project ip vnp4_04b_cross_ip vnp4_04b_cross_ip.xci]
set work_dir $::env(P4FAB_VENDOR_EXAMPLE_WORK)
create_project inspect_vendor_example [file join $work_dir seed] -part xck26-sfvc784-2LV-c -force
read_ip $xci
open_example_project -force -dir $work_dir [get_ips vnp4_04b_cross_ip]
puts "VENDOR_EXAMPLE_ROOT=$work_dir"
close_project
exit
