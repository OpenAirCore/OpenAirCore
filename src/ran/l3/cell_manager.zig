//! RAN Layer 3 cell manager skeleton.
//!
//! Corresponds to O5G `cellm`: owns per-cell state and cell setup progression.

const common = @import("common");
const lifecycle = common.lifecycle;

/// Cell manager state.
pub const CellManager = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    cell_id: common.types.CellId = 1,
    cell_setup_done: bool = false,

    /// Initializes the cell manager.
    pub fn init(cell_id: common.types.CellId) lifecycle.Error!CellManager {
        var self = CellManager{ .cell_id = cell_id };
        try self.lifecycle.initialize();
        return self;
    }

    /// Releases cell manager resources.
    pub fn deinit(self: *CellManager) void {
        self.lifecycle.deinitialize();
        self.cell_setup_done = false;
    }

    /// Starts the cell manager.
    pub fn start(self: *CellManager) lifecycle.Error!void {
        try self.lifecycle.start();
    }

    /// Stops the cell manager.
    pub fn stop(self: *CellManager) lifecycle.Error!void {
        try self.lifecycle.stop();
        self.cell_setup_done = false;
    }

    /// Returns true when the cell manager is running.
    pub fn isRunning(self: *const CellManager) bool {
        return self.lifecycle.isRunning();
    }

    /// Marks the cell setup procedure as complete.
    pub fn onCellSetupComplete(self: *CellManager) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        self.cell_setup_done = true;
    }
};
