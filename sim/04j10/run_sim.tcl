set script_dir [file dirname [file normalize [info script]]]
set work_dir [file join $script_dir work]
file delete -force $work_dir
create_project packet_reset_tree_sim $work_dir -part xck26-sfvc784-2LV-c -force
set_property target_language Verilog [current_project]

foreach {name} {packet_rst_100m_model packet_rst_125m_model} {
  create_ip -name proc_sys_reset -vendor xilinx.com -library ip -version 5.0 -module_name $name
  set_property -dict [list CONFIG.C_EXT_RESET_HIGH {1} CONFIG.C_AUX_RESET_HIGH {0}] [get_ips $name]
  generate_target simulation [get_ips $name]
}

add_files -fileset sim_1 [file join $script_dir tb_packet_reset_tree.sv]
set_property top tb_packet_reset_tree [get_filesets sim_1]
update_compile_order -fileset sim_1
launch_simulation
run all
close_sim
close_project
