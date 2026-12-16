transcript file ace_dir_sim.log
onbreak {resume}

if {[file exists work]} { catch { vdel -all -lib work }; file delete -force work }
vlib work

vlog -lint \
    ../rtl/interconnect/request_arbiter.v \
    ../rtl/directory/directory_table.v \
    ../rtl/ace/ace_directory_controller.v \
    ../tb/ace/tb_ace_directory_controller.v

vsim -onfinish stop -voptargs=+acc -gNUM_CORES=4 work.tb_ace_directory_controller
run -all

vsim -onfinish stop -voptargs=+acc -gNUM_CORES=8 work.tb_ace_directory_controller
run -all
quit
