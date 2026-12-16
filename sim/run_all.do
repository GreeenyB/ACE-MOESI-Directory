transcript file all_sim.log
onbreak {resume}

if {[file exists work]} { catch { vdel -all -lib work }; file delete -force work }
vlib work

vlog -lint \
    ../rtl/interconnect/request_arbiter.v \
    ../rtl/directory/directory_table.v \
    ../rtl/ace/ace_directory_controller.v \
    ../rtl/cache/ace_l1d_agent.v \
    ../rtl/memory/backing_line_mem.v \
    ../rtl/top/bist_exerciser.v \
    ../rtl/top/ace_moesi_system_top.v \
    ../tb/ace/tb_ace_directory_controller.v \
    ../tb/coherence/tb_ace_moesi_system.v

vsim -onfinish stop -voptargs=+acc -gNUM_CORES=4 work.tb_ace_directory_controller
run -all

vsim -onfinish stop -voptargs=+acc -gNUM_CORES=8 work.tb_ace_directory_controller
run -all

vsim -onfinish stop -voptargs=+acc work.tb_ace_moesi_system
run -all
quit
