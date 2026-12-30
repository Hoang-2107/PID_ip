# Dong goi IP + tao block design + bitstream + XSA.  Tao lai tu dau thu muc vivado/
set root [file normalize [file join [file dirname [info script]] ..]]
set part xc7a35ticsg324-1L

# ---- 1. Dong goi pid_axi thanh IP ----
create_project -in_memory -part $part
add_files [list $root/rtl/pid_ip.v $root/rtl/pid_axi.v]
set_property top pid_axi [current_fileset]
ipx::package_project -root_dir $root/ip_repo/pid_axi -vendor user.org -library user \
    -taxonomy /UserIP -import_files -force
set_property name         pid_axi              [ipx::current_core]
set_property version      1.0                  [ipx::current_core]
set_property display_name "PID Q8.8 AXI4-Lite" [ipx::current_core]
ipx::create_xgui_files [ipx::current_core]
ipx::update_checksums  [ipx::current_core]
ipx::check_integrity   [ipx::current_core]
ipx::save_core         [ipx::current_core]
close_project

# ---- 2. Project + block design ----
set_param board.repoPaths [list D:/VivadoBoards/board_files]
create_project pid_soc $root/vivado -part $part -force
set_property board_part digilentinc.com:arty-a7-35:part0:1.1 [current_project]
set_property ip_repo_paths $root/ip_repo [current_project]
update_ip_catalog
create_bd_design design_1

create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz clk_wiz_0
set_property -dict [list CONFIG.CLK_IN1_BOARD_INTERFACE {sys_clock} \
    CONFIG.RESET_BOARD_INTERFACE {reset} CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {100.000}] [get_bd_cells clk_wiz_0]
apply_bd_automation -rule xilinx.com:bd_rule:board -config {Board_Interface {sys_clock ( System clock ) } Manual_Source {Auto}} [get_bd_pins clk_wiz_0/clk_in1]
apply_bd_automation -rule xilinx.com:bd_rule:board -config {Board_Interface {reset ( System Reset ) } Manual_Source {Auto}} [get_bd_pins clk_wiz_0/reset]

create_bd_cell -type ip -vlnv xilinx.com:ip:microblaze microblaze_0
apply_bd_automation -rule xilinx.com:bd_rule:microblaze -config { \
    axi_intc {0} axi_periph {Enabled} cache {None} clk {/clk_wiz_0/clk_out1 (100 MHz)} \
    cores {1} debug_module {Debug Only} ecc {None} local_mem {64KB} preset {None}} [get_bd_cells microblaze_0]

create_bd_cell -type ip -vlnv xilinx.com:ip:axi_uartlite axi_uartlite_0
set_property -dict [list CONFIG.UARTLITE_BOARD_INTERFACE {usb_uart} CONFIG.C_BAUDRATE {9600}] [get_bd_cells axi_uartlite_0]
create_bd_cell -type ip -vlnv user.org:user:pid_axi:1.0 pid_axi_0

foreach pin {axi_uartlite_0/S_AXI pid_axi_0/s_axi} {
    apply_bd_automation -rule xilinx.com:bd_rule:axi4 -config [list \
        Clk_master {/clk_wiz_0/clk_out1 (100 MHz)} Clk_slave {Auto} Clk_xbar {Auto} \
        Master {/microblaze_0 (Periph)} Slave /$pin ddr_seg {Auto} intc_ip {New AXI Interconnect} master_apm {0}] \
        [get_bd_intf_pins $pin]
}
apply_bd_automation -rule xilinx.com:bd_rule:board -config {Board_Interface {usb_uart ( USB UART ) } Manual_Source {Auto}} [get_bd_intf_pins axi_uartlite_0/UART]
assign_bd_address
regenerate_bd_layout
validate_bd_design
save_bd_design

# ---- 3. Bitstream + XSA ----
add_files -norecurse [make_wrapper -files [get_files design_1.bd] -top]
set_property top design_1_wrapper [current_fileset]
update_compile_order -fileset sources_1
launch_runs impl_1 -to_step write_bitstream -jobs 3
wait_on_run impl_1
puts "IMPL_STATUS [get_property STATUS [get_runs impl_1]]"
puts "IMPL_WNS [get_property STATS.WNS [get_runs impl_1]] WHS [get_property STATS.WHS [get_runs impl_1]]"
foreach s [get_bd_addr_segs -of_objects [get_bd_addr_spaces microblaze_0/Data]] {
    puts "ADDR $s [get_property OFFSET $s] [get_property RANGE $s]"
}
write_hw_platform -fixed -include_bit -force -file $root/pid_soc.xsa
open_run impl_1
report_utilization -file $root/vivado/utilization.rpt
close_project
