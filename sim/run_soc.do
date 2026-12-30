transcript file soc_sim.log
onbreak {resume}

if {[file exists work_soc]} { catch { vdel -all -lib work_soc }; file delete -force work_soc }
vlib work_soc

vlog -work work_soc +incdir+../rtl/ace_tile +incdir+../rtl/cpu \
    ../rtl/interconnect/request_arbiter.v \
    ../rtl/directory/directory_table.v \
    ../rtl/ace/ace_directory_controller.v \
    ../rtl/cpu/ALU.v \
    ../rtl/cpu/AluDecoder.v \
    ../rtl/cpu/BranchDecoder.v \
    ../rtl/cpu/BTB.v \
    ../rtl/cpu/BPU.v \
    ../rtl/cpu/ControlUnit.v \
    ../rtl/cpu/EX_MEM.v \
    ../rtl/cpu/Extend.v \
    ../rtl/cpu/HazardUnit_v2.v \
    ../rtl/cpu/ID_EX.v \
    ../rtl/cpu/IF_ID.v \
    ../rtl/cpu/MainDecoder.v \
    ../rtl/cpu/MEM_WB.v \
    ../rtl/cpu/mux2_1.v \
    ../rtl/cpu/data_mem.v \
    ../rtl/cpu/PC.v \
    ../rtl/cpu/PHT.v \
    ../rtl/cpu/PIM.v \
    ../rtl/cpu/RegFile.v \
    ../rtl/cpu/RV32IA.v \
    ../rtl/cpu/acc_cmp.v \
    ../rtl/cpu/access.v \
    ../rtl/cpu/amo_alu.v \
    ../rtl/cpu/atomic_decoder.v \
    ../rtl/cpu/fetch_pipe.v \
    ../rtl/cpu/icache.v \
    ../rtl/cpu/icache_controller.v \
    ../rtl/cpu/plru.v \
    ../rtl/cpu/ram.v \
    ../rtl/cpu/tag_mem.v \
    ../rtl/cpu/cache_replacement.v \
    ../rtl/cpu/cache_L2.v \
    ../rtl/cpu/cache_L2_controller.v \
    ../rtl/ace_tile/l1d_ace_master.v \
    ../rtl/ace_tile/l1d_atomic_bridge.v \
    ../rtl/ace_tile/l1d_snoop.v \
    ../rtl/ace_tile/l1d_victim_buffer.v \
    ../rtl/ace_tile/mmio_bypass.v \
    ../rtl/ace_tile/ace_core_tile.v \
    ../rtl/top/rv32ia_ace_soc_top.v \
    ../tb/system/tb_rv32ia_ace_soc.v

vsim -onfinish stop -voptargs=+acc work_soc.tb_rv32ia_ace_soc
run -all
quit
