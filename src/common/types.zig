//! Shared 3GPP identifiers and time-domain types.

const std = @import("std");

/// Public Land Mobile Network identity.
pub const PlmnId = struct {
    mcc: [3]u8,
    mnc: [2]u8,

    /// Returns true when two PLMN identities are identical.
    pub fn eql(a: PlmnId, b: PlmnId) bool {
        return std.mem.eql(u8, &a.mcc, &b.mcc) and std.mem.eql(u8, &a.mnc, &b.mnc);
    }
};

/// System frame number and slot number pair.
pub const SfnSlot = struct {
    sfn: u16 = 0,
    slot: u16 = 0,

    /// Advances the slot counter, wrapping at the given slots-per-frame.
    pub fn advance(self: *SfnSlot, slots_per_frame: u16) void {
        std.debug.assert(slots_per_frame > 0);
        self.slot += 1;
        if (self.slot >= slots_per_frame) {
            self.slot = 0;
            self.sfn +%= 1;
        }
    }
};

/// IPv4 address stored in network byte order as four octets.
pub const Ipv4Addr = struct {
    octets: [4]u8,

    /// Returns true when two IPv4 addresses are identical.
    pub fn eql(a: Ipv4Addr, b: Ipv4Addr) bool {
        return std.mem.eql(u8, &a.octets, &b.octets);
    }
};

/// Logical UE identifier used by RAN/CN/UE contexts.
pub const UeId = u32;
/// Logical cell identifier.
pub const CellId = u32;
/// Logical NodeB / gNB identifier.
pub const NodeId = u32;

test "shared types compare and advance correctly" {
    const plmn_a = PlmnId{ .mcc = .{ 0, 0, 1 }, .mnc = .{ 0, 1 } };
    const plmn_b = PlmnId{ .mcc = .{ 0, 0, 1 }, .mnc = .{ 0, 1 } };
    try std.testing.expect(plmn_a.eql(plmn_b));

    var slot = SfnSlot{ .sfn = 0, .slot = 19 };
    slot.advance(20);
    try std.testing.expectEqual(@as(u16, 1), slot.sfn);
    try std.testing.expectEqual(@as(u16, 0), slot.slot);

    const ip = Ipv4Addr{ .octets = .{ 10, 45, 1, 2 } };
    try std.testing.expect(ip.eql(.{ .octets = .{ 10, 45, 1, 2 } }));
}
