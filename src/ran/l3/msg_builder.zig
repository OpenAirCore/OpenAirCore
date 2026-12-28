//! RAN Layer 3 RRC/NGAP message builder skeleton.

/// Builder entry point for RRC and NGAP messages.
///
/// Concrete ASN.1 encoding is intentionally omitted from the initial
/// framework; this type establishes the module boundary used by L3 managers.
pub const MessageBuilder = struct {
    /// Initializes a message builder.
    pub fn init() MessageBuilder {
        return .{};
    }
};
