package chipyard

import org.chipsalliance.cde.config.{Config}

// Trial configs for the next Aurora chip. Every one has the same uncore:
// 512 KB shared L2, one 64-bit memory port, so only the core changes.
class AuroraCVA6Config extends Config(
  new cva6.WithNCVA6Cores(1) ++
  new freechips.rocketchip.subsystem.WithoutTLMonitors ++
  new chipyard.config.AbstractConfig)

class AuroraRocketConfig extends Config(
  new freechips.rocketchip.rocket.WithNHugeCores(1) ++
  new freechips.rocketchip.subsystem.WithoutTLMonitors ++
  new chipyard.config.AbstractConfig)

class AuroraMediumBoomConfig extends Config(
  new boom.v3.common.WithNMediumBooms(1) ++
  new freechips.rocketchip.subsystem.WithoutTLMonitors ++
  new chipyard.config.AbstractConfig)

class AuroraLargeBoomConfig extends Config(
  new boom.v3.common.WithNLargeBooms(1) ++
  new chipyard.config.WithSystemBusWidth(128) ++
  new freechips.rocketchip.subsystem.WithoutTLMonitors ++
  new chipyard.config.AbstractConfig)

class AuroraMegaBoomConfig extends Config(
  new boom.v3.common.WithNMegaBooms(1) ++
  new chipyard.config.WithSystemBusWidth(128) ++
  new freechips.rocketchip.subsystem.WithoutTLMonitors ++
  new chipyard.config.AbstractConfig)

// Candidate base for the next chip: four 2-wide BOOM cores, one with the
// Gemmini AI engine (16 x 16 INT8 multipliers, 256 KB scratchpad).
class AuroraQuadBoomGemminiConfig extends Config(
  new chipyard.config.WithMultiRoCC ++
  new chipyard.config.WithMultiRoCCGemmini(0)(gemmini.GemminiConfigs.defaultConfig) ++
  new boom.v3.common.WithNMediumBooms(4) ++
  new chipyard.config.WithSystemBusWidth(128) ++
  new freechips.rocketchip.subsystem.WithoutTLMonitors ++
  new chipyard.config.AbstractConfig)

// Medium BOOM with our own NPU2; a fast serial port, because simulated Linux prints a lot
class AuroraBoomNpu2Config extends Config(
  new chipyard.example.WithAuroraNpu2 ++
  new boom.v3.common.WithNMediumBooms(1) ++
  new chipyard.config.WithUARTInitBaudRate(BigInt(31250000L)) ++
  // the serial receiver of the test bench needs at least 16 of its clocks per bit
  new chipyard.harness.WithHarnessBinderClockFreqMHz(500.0) ++
  new freechips.rocketchip.subsystem.WithoutTLMonitors ++
  new chipyard.config.AbstractConfig)
