//! RAN Layer 2 PDCP sublayer skeleton.

const shared = @import("shared");

/// Packet Data Convergence Protocol sublayer.
pub const Pdcp = shared.component.Component("RAN.L2.PDCP");
