package chipyard

import org.chipsalliance.cde.config.Config

// Medium BOOM as in g1/next (512 KB second cache), and the same with the glasses instructions
class AuroraMediumBoomConfig extends Config(
  new boom.v3.common.WithNMediumBooms(1) ++
  new freechips.rocketchip.subsystem.WithoutTLMonitors ++
  new chipyard.config.AbstractConfig)
class AuroraBoomGlassesConfig extends Config(
  new chipyard.example.WithAuroraGlasses ++
  new AuroraMediumBoomConfig)
