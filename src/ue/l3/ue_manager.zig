//! UE Layer 3 UE manager skeleton.
//!
//! Corresponds to O5G `o5gue/l3/src/uem`.

const common = @import("common");
const lifecycle = common.lifecycle;

/// UE L3 state.
pub const UeManager = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    cell_search_done: bool = false,

    /// Initializes the UE L3 manager.
    pub fn init() lifecycle.Error!UeManager {
        var self = UeManager{};
        try self.lifecycle.initialize();
        return self;
    }

    /// Releases UE L3 resources.
    pub fn deinit(self: *UeManager) void {
        self.lifecycle.deinitialize();
        self.cell_search_done = false;
    }

    /// Starts the UE L3 manager.
    pub fn start(self: *UeManager) lifecycle.Error!void {
        try self.lifecycle.start();
    }

    /// Stops the UE L3 manager.
    pub fn stop(self: *UeManager) lifecycle.Error!void {
        try self.lifecycle.stop();
        self.cell_search_done = false;
    }

    /// Returns true when UE L3 is running.
    pub fn isRunning(self: *const UeManager) bool {
        return self.lifecycle.isRunning();
    }

    /// Marks cell search as complete.
    pub fn onCellSearchSuccess(self: *UeManager) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        self.cell_search_done = true;
    }
};
