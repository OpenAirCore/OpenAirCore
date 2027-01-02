//! RAN L1 uplink processing skeleton.

const shared = @import("shared");
const lifecycle = shared.lifecycle;

/// Uplink slot processing state.
pub const L1Ul = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    processed_slots: u32 = 0,

    /// Initializes uplink L1.
    pub fn init() lifecycle.Error!L1Ul {
        var self = L1Ul{};
        try self.lifecycle.initialize();
        return self;
    }

    /// Releases uplink L1 resources.
    pub fn deinit(self: *L1Ul) void {
        self.lifecycle.deinitialize();
        self.processed_slots = 0;
    }

    /// Starts uplink L1.
    pub fn start(self: *L1Ul) lifecycle.Error!void {
        try self.lifecycle.start();
    }

    /// Stops uplink L1.
    pub fn stop(self: *L1Ul) lifecycle.Error!void {
        try self.lifecycle.stop();
    }

    /// Returns true when uplink L1 is running.
    pub fn isRunning(self: *const L1Ul) bool {
        return self.lifecycle.isRunning();
    }

    /// Processes one uplink slot. Actual PHY processing is added later.
    pub fn onSlot(self: *L1Ul, slot: shared.types.SfnSlot) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        _ = slot;
        self.processed_slots +%= 1;
    }
};
