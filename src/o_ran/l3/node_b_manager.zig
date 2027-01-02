//! RAN Layer 3 NodeB manager skeleton.
//!
//! Corresponds to O5G `nbm`: owns per-NodeB state and the NGAP setup state.

const shared = @import("shared");
const lifecycle = shared.lifecycle;

/// NodeB manager state.
pub const NodeBManager = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    node_id: shared.types.NodeId = 1,
    ng_setup_done: bool = false,

    /// Initializes the NodeB manager.
    pub fn init(node_id: shared.types.NodeId) lifecycle.Error!NodeBManager {
        var self = NodeBManager{ .node_id = node_id };
        try self.lifecycle.initialize();
        return self;
    }

    /// Releases NodeB manager resources.
    pub fn deinit(self: *NodeBManager) void {
        self.lifecycle.deinitialize();
        self.ng_setup_done = false;
    }

    /// Starts the NodeB manager.
    pub fn start(self: *NodeBManager) lifecycle.Error!void {
        try self.lifecycle.start();
    }

    /// Stops the NodeB manager.
    pub fn stop(self: *NodeBManager) lifecycle.Error!void {
        try self.lifecycle.stop();
        self.ng_setup_done = false;
    }

    /// Returns true when the NodeB manager is running.
    pub fn isRunning(self: *const NodeBManager) bool {
        return self.lifecycle.isRunning();
    }

    /// Records completion of the NGAP NG Setup procedure.
    pub fn onNgSetupResponse(self: *NodeBManager) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        self.ng_setup_done = true;
    }
};
