# Timing exceptions for the two-flop synchronizers in the software-reset
# toggle/Gray-code CDC. ASYNC_REG controls implementation, but does not by
# itself remove timing analysis from the asynchronous source to stage one.
set reset_cdc_stage1_cells [concat \
  [get_cells -quiet u_software_reset/controller/request_sync1_reg] \
  [get_cells -quiet u_software_reset/csr/done_sync1_reg] \
  [get_cells -quiet {u_software_reset/csr/seq_gray_sync1_reg[*]}]]

if {[llength $reset_cdc_stage1_cells] != 34} {
  error "expected 34 software-reset CDC stage-one registers, got [llength $reset_cdc_stage1_cells]: $reset_cdc_stage1_cells"
}
set reset_cdc_stage1_d_pins [get_pins -quiet -of_objects $reset_cdc_stage1_cells -filter {REF_PIN_NAME == D}]
if {[llength $reset_cdc_stage1_d_pins] != 34} {
  error "expected 34 software-reset CDC stage-one D pins, got [llength $reset_cdc_stage1_d_pins]"
}
set_false_path -to $reset_cdc_stage1_d_pins
