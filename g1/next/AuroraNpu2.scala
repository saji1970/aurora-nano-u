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

/** g1/npu2/rtl/g1_npu2.sv, unchanged. */
class g1_npu2 extends BlackBox with HasBlackBoxResource {
  val io = IO(new Bundle {
    val clk = Input(Clock()); val rst_n = Input(Bool())
    val req = Input(Bool()); val addr = Input(UInt(32.W)); val we = Input(Bool()); val wdata = Input(UInt(32.W))
    val ack = Output(Bool()); val rdata = Output(UInt(32.W)); val irq = Output(Bool())
    val m_req = Output(Bool()); val m_addr = Output(UInt(32.W)); val m_we = Output(Bool())
    val m_be = Output(UInt(8.W)); val m_wdata = Output(UInt(64.W))
    val m_gnt = Input(Bool()); val m_rvalid = Input(Bool()); val m_rdata = Input(UInt(64.W))
  })
  addResource("/vsrc/g1_npu2_sram.sv")
  addResource("/vsrc/g1_npu2.sv")
}

/** The Aurora NPU2 on a Chipyard chip: registers on the periphery bus, memory
  * through the front bus, so that its reads and writes stay coherent with the caches.
  * The engine wants read answers in order; TileLink may give them in any order, so
  * they wait in `buf`. Writes have no answer on the engine's side: reads, register
  * accesses and the interrupt wait until RAM has confirmed every write. */
class AuroraNpu2(address: BigInt, reads: Int = 32, writes: Int = 8)(implicit p: Parameters)
    extends ClockSinkDomain(ClockSinkParameters())(p) {
  val device = new SimpleDevice("npu2", Seq("aurora,g1-npu2"))
  val regs = TLManagerNode(Seq(TLSlavePortParameters.v1(Seq(TLSlaveParameters.v1(
    address = Seq(AddressSet(address, 0xfff)), resources = device.reg, regionType = RegionType.PUT_EFFECTS,
    supportsGet = TransferSizes(1, 8), supportsPutFull = TransferSizes(1, 8), fifoId = Some(0))), beatBytes = 8)))
  val mem = TLClientNode(Seq(TLMasterPortParameters.v1(Seq(TLMasterParameters.v1(
    name = "aurora-npu2", sourceId = IdRange(0, reads + writes))))))
  val int = IntSourceNode(IntSourcePortSimple(num = 1, resources = device.int))

  override lazy val module = new NpuImpl
  class NpuImpl extends Impl {
    withClockAndReset(clock, reset) {
      val npu = Module(new g1_npu2)
      npu.io.clk := clock; npu.io.rst_n := !reset.asBool

      // memory
      val (m, me) = mem.out(0)
      val rw = log2Ceil(reads)
      val buf = Reg(Vec(reads, UInt(64.W))); val have = RegInit(0.U(reads.W))
      val head, tail = RegInit(0.U((rw + 1).W))
      val full = (tail - head) === reads.U
      val wbusy = RegInit(0.U(writes.W))
      val wsrc = PriorityEncoder(~wbusy)
      val ok = Mux(npu.io.m_we, !wbusy.andR, !full && wbusy === 0.U)
      val get = me.Get(tail(rw - 1, 0), npu.io.m_addr, 3.U)._2
      val put = me.Put(reads.U + wsrc, npu.io.m_addr, 3.U, npu.io.m_wdata)._2
      m.a.valid := npu.io.m_req && ok
      m.a.bits := Mux(npu.io.m_we, put, get)
      npu.io.m_gnt := m.a.ready && ok
      m.d.ready := true.B
      val isW = m.d.bits.source >= reads.U
      val pop = have(head(rw - 1, 0))
      when (m.a.fire && !npu.io.m_we) { tail := tail + 1.U }
      when (pop) { head := head + 1.U }
      when (m.d.fire && !isW) { buf(m.d.bits.source(rw - 1, 0)) := m.d.bits.data }
      have := (have | Mux(m.d.fire && !isW, UIntToOH(m.d.bits.source(rw - 1, 0), reads), 0.U)) &
        ~Mux(pop, UIntToOH(head(rw - 1, 0), reads), 0.U)
      wbusy := (wbusy | Mux(m.a.fire && npu.io.m_we, UIntToOH(wsrc, writes), 0.U)) &
        ~Mux(m.d.fire && isW, UIntToOH(m.d.bits.source - reads.U, writes), 0.U)
      npu.io.m_rvalid := pop
      npu.io.m_rdata := buf(head(rw - 1, 0))
      m.b.ready := true.B; m.c.valid := false.B; m.c.bits := DontCare; m.e.valid := false.B; m.e.bits := DontCare
      int.out(0)._1(0) := RegNext(npu.io.irq && wbusy === 0.U, false.B)

      // registers: one access at a time, 32 bits each (software uses nothing else)
      val (r, re) = regs.in(0)
      val busy, answered = RegInit(false.B)
      val a = Reg(r.a.bits.cloneType); val data = Reg(UInt(32.W))
      val isGet = a.opcode === TLMessages.Get
      r.a.ready := !busy
      when (r.a.fire) { a := r.a.bits; busy := true.B; answered := false.B }
      npu.io.req := busy && !answered && wbusy === 0.U
      npu.io.addr := a.address; npu.io.we := !isGet
      npu.io.wdata := Mux(a.address(2), a.data(63, 32), a.data(31, 0))
      when (npu.io.req && npu.io.ack) { answered := true.B; data := npu.io.rdata }
      r.d.valid := busy && answered
      r.d.bits := Mux(isGet, re.AccessAck(a, Fill(2, data)), re.AccessAck(a))
      when (r.d.fire) { busy := false.B }
      r.b.valid := false.B; r.b.bits := DontCare; r.c.ready := true.B; r.e.ready := true.B
    }
  }
}

case object AuroraNpu2Key extends Field[Option[BigInt]](None)
case object AuroraNpu2Injector extends testchipip.soc.SubsystemInjector((p, sys) => {
  p(AuroraNpu2Key).foreach { address =>
    implicit val q: Parameters = p
    val pbus = sys.locateTLBusWrapper(PBUS); val fbus = sys.locateTLBusWrapper(FBUS)
    val npu = fbus { LazyModule(new AuroraNpu2(address)(p)) }
    npu.clockNode := fbus.fixedClockNode
    pbus.coupleTo("aurora-npu2") { npu.regs := TLFragmenter(8, pbus.blockBytes) := TLBuffer() := _ }
    fbus.coupleFrom("aurora-npu2") { _ := TLBuffer() := npu.mem }
    sys.ibus.fromSync := npu.int
  }
})
class WithAuroraNpu2(address: BigInt = 0x43040000L) extends Config((site, here, up) => {
  case AuroraNpu2Key => Some(address)
  case testchipip.soc.SubsystemInjectorKey => up(testchipip.soc.SubsystemInjectorKey) + AuroraNpu2Injector
})
