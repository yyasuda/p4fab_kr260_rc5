# The request/ack mailbox holds held_bundle stable from src_send until the
# destination captures it and returns ack.  Constrain every bundle bit to
# arrive within one 125 MHz destination clock; this is not a false-path waiver.
set cfg_mailbox_src [get_pins -hier -regexp {^.*/gem0_pause_config/inst/cdc/held_bundle_reg\[[0-9]+\]/C$}]
set cfg_mailbox_dst [get_pins -hier -regexp {^.*/gem0_pause_config/inst/cdc/dst_bundle_reg\[[0-9]+\]/D$}]
set_max_delay -datapath_only 8.000 -from $cfg_mailbox_src -to $cfg_mailbox_dst
set_bus_skew 8.000 -from $cfg_mailbox_src -to $cfg_mailbox_dst
