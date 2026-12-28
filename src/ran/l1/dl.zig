//! RAN L1 downlink processing skeleton.

const common = @import("common");
const lifecycle = common.lifecycle;

/// Downlink slot processing state.
pub const L1Dl = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    processed_slots: u32 = 0,

    /// Initializes downlink L1.
    pub fn init() lifecycle.Error!L1Dl {
        var self = L1Dl{};
        try self.lifecycle.initialize();
        return self;
    }

    /// Releases downlink L1 resources.
    pub fn deinit(self: *L1Dl) void {
        self.lifecycle.deinitialize();
        self.processed_slots = 0;
    }

    /// Starts downlink L1.
    pub fn start(self: *L1Dl) lifecycle.Error!void {
        try self.lifecycle.start();
    }

    /// Stops downlink L1.
    pub fn stop(self: *L1Dl) lifecycle.Error!void {
        try self.lifecycle.stop();
    }

    /// Returns true when downlink L1 is running.
    pub fn isRunning(self: *const L1Dl) bool {
        return self.lifecycle.isRunning();
    }

    /// Processes one downlink slot. Actual PHY processing is added later.
    pub fn onSlot(self: *L1Dl, slot: common.types.SfnSlot) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        _ = slot;
        self.processed_slots +%= 1;
    }
};
