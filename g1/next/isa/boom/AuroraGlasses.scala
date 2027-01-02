package chipyard.example

import chisel3._
import chisel3.util._
import org.chipsalliance.cde.config.{Config, Parameters}
import freechips.rocketchip.diplomacy._
import freechips.rocketchip.tile._

/** g1/next/isa/rtl/g1x_ops.sv, unchanged: the same arithmetic as behind CVA6. */
class g1x_ops extends BlackBox with HasBlackBoxResource {
  val io = IO(new Bundle {
    val clk = Input(Clock()); val rst_n = Input(Bool())
    val valid_i = Input(Bool()); val op_i = Input(UInt(2.W)); val a_i = Input(UInt(64.W)); val b_i = Input(UInt(64.W))
    val valid_o = Output(Bool()); val y_o = Output(UInt(64.W))
  })
  addResource("/vsrc/g1x_ops.sv")
}

/** The glasses instructions on BOOM's port for added instructions (RoCC). */
class AuroraGlasses(opcodes: OpcodeSet)(implicit p: Parameters) extends LazyRoCC(opcodes) {
  override lazy val module = new LazyRoCCModuleImp(this) {
    val ops = Module(new g1x_ops)
    val out = Module(new Queue(new RoCCResponse, 4, flow = true))
    val inside = RegInit(0.U(3.W))                 // accepted, answer not yet taken
    inside := inside + io.cmd.fire - io.resp.fire
    io.cmd.ready := inside < 4.U
    ops.io.clk := clock; ops.io.rst_n := !reset.asBool
    ops.io.valid_i := io.cmd.fire; ops.io.op_i := io.cmd.bits.inst.funct(1, 0)
    ops.io.a_i := io.cmd.bits.rs1; ops.io.b_i := io.cmd.bits.rs2
    out.io.enq.valid := ops.io.valid_o
    out.io.enq.bits.data := ops.io.y_o
    out.io.enq.bits.rd := ShiftRegister(io.cmd.bits.inst.rd, 2)
    io.resp <> out.io.deq
    io.busy := inside =/= 0.U
    io.interrupt := false.B
  }
}
class WithAuroraGlasses extends Config((site, here, up) => {
  case BuildRoCC => up(BuildRoCC) ++ Seq((p: Parameters) => LazyModule(new AuroraGlasses(OpcodeSet.custom0)(p)))
})
