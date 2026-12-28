set script_dir [file dirname [file normalize [info script]]]
set root_dir [file dirname [file dirname $script_dir]]
set xci [file join $root_dir build_04h3 p4 vivado_project ip vnp4_04b_cross_ip vnp4_04b_cross_ip.xci]
set ip_dir [file dirname $xci]
set dpi_pkg [file join $ip_dir src hw simulation vitis_net_p4_dpi_pkg.sv]
set design_pkg [file join $ip_dir src verilog vnp4_04b_cross_ip_pkg.sv]
set dpi_driver [file join $::env(XILINX_VIVADO) data ip xilinx vitis_net_p4_v2_5 bin vitisnetp4_drv_dpi.so]
set tb [file join $script_dir tb_04h3_timestamp.sv]
set work_dir $::env(P4FAB_04H3_SIM_WORK)

create_project p4fab_04h3_vnp4_sim $work_dir -part xck26-sfvc784-2LV-c -force
set_property target_language Verilog [current_project]
read_ip $xci
add_files -fileset sim_1 [list $dpi_pkg $design_pkg]
add_files -fileset sim_1 $dpi_driver
add_files -fileset sim_1 $tb
set_property top tb_04h3_timestamp [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
update_compile_order -fileset sim_1
launch_simulation -simset sim_1 -mode behavioral
run all
close_sim
close_project
exit
