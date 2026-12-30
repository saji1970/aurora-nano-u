package chipyard.example

import chisel3._
import chisel3.util._
import org.chipsalliance.cde.config.{Config, Field, Parameters}
import freechips.rocketchip.diplomacy._
import freechips.rocketchip.interrupts._
import freechips.rocketchip.prci._
import freechips.rocketchip.resources.SimpleDevice
import freechips.rocketchip.subsystem._
import freechips.rocketchip.tilelink._

/** g1/next/eye with a simulated camera. */
class g1n_eye_sim extends BlackBox with HasBlackBoxResource {
  val io = IO(new Bundle {
    val clk = Input(Clock()); val rst_n = Input(Bool())
    val req = Input(Bool()); val addr = Input(UInt(32.W)); val we = Input(Bool()); val wdata = Input(UInt(32.W))
    val ack = Output(Bool()); val rdata = Output(UInt(32.W)); val irq = Output(Bool()); val lamp = Output(Bool())
    val p_req = Output(Bool()); val p_addr = Output(UInt(32.W)); val p_wdata = Output(UInt(64.W)); val p_gnt = Input(Bool())
  })
  for (f <- Seq("g1_npu2_sram.sv", "g1_npu2.sv", "g1n_sha256.sv", "g1n_gate.sv", "g1n_eye.sv", "eye_camera.sv")) addResource("/vsrc/" + f)
}

/** The eye on a Chipyard chip: registers on the periphery bus; photos are written to RAM through
  * the front bus. The eye has no way to read memory: its bus port offers writes only. */
class AuroraEye(address: BigInt, writes: Int = 8)(implicit p: Parameters)
    extends ClockSinkDomain(ClockSinkParameters())(p) {
  val device = new SimpleDevice("eye", Seq("aurora,eye"))
  val regs = TLManagerNode(Seq(TLSlavePortParameters.v1(Seq(TLSlaveParameters.v1(
    address = Seq(AddressSet(address, 0xfff)), resources = device.reg, regionType = RegionType.PUT_EFFECTS,
    supportsGet = TransferSizes(1, 8), supportsPutFull = TransferSizes(1, 8), fifoId = Some(0))), beatBytes = 8)))
  val mem = TLClientNode(Seq(TLMasterPortParameters.v1(Seq(TLMasterParameters.v1(
    name = "aurora-eye", sourceId = IdRange(0, writes))))))
  val int = IntSourceNode(IntSourcePortSimple(num = 1, resources = device.int))

  override lazy val module = new EyeImpl
  class EyeImpl extends Impl {
    withClockAndReset(clock, reset) {
      val eye = Module(new g1n_eye_sim)
      eye.io.clk := clock; eye.io.rst_n := !reset.asBool
      val (m, me) = mem.out(0)
      val wbusy = RegInit(0.U(writes.W))
      val wsrc = PriorityEncoder(~wbusy)
      m.a.valid := eye.io.p_req && !wbusy.andR
      m.a.bits := me.Put(wsrc, eye.io.p_addr, 3.U, eye.io.p_wdata)._2
      eye.io.p_gnt := m.a.ready && !wbusy.andR
      m.d.ready := true.B
      wbusy := (wbusy | Mux(m.a.fire, UIntToOH(wsrc, writes), 0.U)) & ~Mux(m.d.fire, UIntToOH(m.d.bits.source, writes), 0.U)
      m.b.ready := true.B; m.c.valid := false.B; m.c.bits := DontCare; m.e.valid := false.B; m.e.bits := DontCare
      int.out(0)._1(0) := RegNext(eye.io.irq && wbusy === 0.U, false.B)

      // registers: one access at a time, 32 bits each
      val (r, re) = regs.in(0)
      val busy, answered = RegInit(false.B)
      val a = Reg(r.a.bits.cloneType); val data = Reg(UInt(32.W))
      val isGet = a.opcode === TLMessages.Get
      r.a.ready := !busy
      when (r.a.fire) { a := r.a.bits; busy := true.B; answered := false.B }
      eye.io.req := busy && !answered
      eye.io.addr := a.address; eye.io.we := !isGet
      eye.io.wdata := Mux(a.address(2), a.data(63, 32), a.data(31, 0))
      when (eye.io.req && eye.io.ack) { answered := true.B; data := eye.io.rdata }
      r.d.valid := busy && answered
      r.d.bits := Mux(isGet, re.AccessAck(a, Fill(2, data)), re.AccessAck(a))
      when (r.d.fire) { busy := false.B }
      r.b.valid := false.B; r.b.bits := DontCare; r.c.ready := true.B; r.e.ready := true.B
    }
  }
}

case object AuroraEyeKey extends Field[Option[BigInt]](None)
case object AuroraEyeInjector extends testchipip.soc.SubsystemInjector((p, sys) => {
  p(AuroraEyeKey).foreach { address =>
    implicit val q: Parameters = p
    val pbus = sys.locateTLBusWrapper(PBUS); val fbus = sys.locateTLBusWrapper(FBUS)
    val eye = fbus { LazyModule(new AuroraEye(address)(p)) }
    eye.clockNode := fbus.fixedClockNode
    pbus.coupleTo("aurora-eye") { eye.regs := TLFragmenter(8, pbus.blockBytes) := TLBuffer() := _ }
    fbus.coupleFrom("aurora-eye") { _ := TLBuffer() := eye.mem }
    sys.ibus.fromSync := eye.int
  }
})
class WithAuroraEye(address: BigInt = 0x43050000L) extends Config((site, here, up) => {
  case AuroraEyeKey => Some(address)
  case testchipip.soc.SubsystemInjectorKey => up(testchipip.soc.SubsystemInjectorKey) + AuroraEyeInjector
})
