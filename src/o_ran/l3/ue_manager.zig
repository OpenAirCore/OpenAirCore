//! RAN Layer 3 UE manager skeleton.
//!
//! Corresponds to O5G `uem`: tracks RRC-connected UEs for a cell.

const common = @import("common");
const lifecycle = common.lifecycle;

/// UE manager state.
pub const UeManager = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    connected_ues: u32 = 0,

    /// Initializes the UE manager.
    pub fn init() lifecycle.Error!UeManager {
        var self = UeManager{};
        try self.lifecycle.initialize();
        return self;
    }

    /// Releases UE manager resources.
    pub fn deinit(self: *UeManager) void {
        self.lifecycle.deinitialize();
        self.connected_ues = 0;
    }

    /// Starts the UE manager.
    pub fn start(self: *UeManager) lifecycle.Error!void {
        try self.lifecycle.start();
    }

    /// Stops the UE manager.
    pub fn stop(self: *UeManager) lifecycle.Error!void {
        try self.lifecycle.stop();
        self.connected_ues = 0;
    }

    /// Returns true when the UE manager is running.
    pub fn isRunning(self: *const UeManager) bool {
        return self.lifecycle.isRunning();
    }

    /// Registers a newly connected UE.
    pub fn onUeConnected(self: *UeManager) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        self.connected_ues +%= 1;
    }
};
