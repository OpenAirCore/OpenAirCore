//! RAN Layer 3 skeleton.
//!
//! Organizes L3 managers as independent Zig modules matching the O5G layout:
//! NodeB manager (NBM), cell manager (CellM), UE manager (UEM), and message
//! builders for RRC/NGAP, driven by the `RAN_L3_Task` thread.

const shared = @import("shared");
const lifecycle = shared.lifecycle;

pub const cell_manager = @import("cell_manager.zig");
pub const msg_builder = @import("msg_builder.zig");
pub const node_b_manager = @import("node_b_manager.zig");
pub const ue_manager = @import("ue_manager.zig");

/// Top-level RAN L3 object.
pub const L3 = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    /// Background thread corresponding to O5G `RAN_L3_Task`.
    worker: shared.thread.Worker,
    node_b_manager_instance: node_b_manager.NodeBManager,
    cell_manager_instance: cell_manager.CellManager,
    ue_manager_instance: ue_manager.UeManager,
    message_builder: msg_builder.MessageBuilder,

    /// Initializes all L3 managers.
    pub fn init(node_id: shared.types.NodeId, cell_id: shared.types.CellId) lifecycle.Error!L3 {
        var self = L3{
            .worker = shared.thread.Worker.init("RAN_L3_Task"),
            .node_b_manager_instance = try node_b_manager.NodeBManager.init(node_id),
            .cell_manager_instance = try cell_manager.CellManager.init(cell_id),
            .ue_manager_instance = try ue_manager.UeManager.init(),
            .message_builder = msg_builder.MessageBuilder.init(),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops the L3 task and releases all L3 managers.
    pub fn deinit(self: *L3) void {
        self.worker.deinit();
        self.ue_manager_instance.deinit();
        self.cell_manager_instance.deinit();
        self.node_b_manager_instance.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts all L3 managers followed by the `RAN_L3_Task` OS thread.
    pub fn start(self: *L3) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.node_b_manager_instance.start();
        errdefer self.node_b_manager_instance.stop() catch {};
        try self.cell_manager_instance.start();
        errdefer self.cell_manager_instance.stop() catch {};
        try self.ue_manager_instance.start();
        errdefer self.ue_manager_instance.stop() catch {};
        try self.worker.start();
    }

    /// Stops and joins the L3 task, then stops all L3 managers.
    pub fn stop(self: *L3) lifecycle.Error!void {
        self.worker.stop();
        try self.ue_manager_instance.stop();
        try self.cell_manager_instance.stop();
        try self.node_b_manager_instance.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when L3 is running.
    pub fn isRunning(self: *const L3) bool {
        return self.lifecycle.isRunning();
    }
};
