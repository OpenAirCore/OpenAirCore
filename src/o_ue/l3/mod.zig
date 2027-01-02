//! UE Layer 3 skeleton.

const shared = @import("shared");
const lifecycle = shared.lifecycle;

pub const ue_manager = @import("ue_manager.zig");

/// Top-level UE L3 object.
pub const L3 = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    /// Background thread corresponding to O5G `UE_L3_Task`.
    worker: shared.thread.Worker,
    ue_manager_instance: ue_manager.UeManager,

    /// Initializes UE L3.
    pub fn init() lifecycle.Error!L3 {
        var self = L3{
            .worker = shared.thread.Worker.init("UE_L3_Task"),
            .ue_manager_instance = try ue_manager.UeManager.init(),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops the L3 task and releases UE L3 resources.
    pub fn deinit(self: *L3) void {
        self.worker.deinit();
        self.ue_manager_instance.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts the UE L3 manager and `UE_L3_Task` OS thread.
    pub fn start(self: *L3) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.ue_manager_instance.start();
        errdefer self.ue_manager_instance.stop() catch {};
        try self.worker.start();
    }

    /// Stops and joins the UE L3 task thread.
    pub fn stop(self: *L3) lifecycle.Error!void {
        self.worker.stop();
        try self.ue_manager_instance.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when UE L3 is running.
    pub fn isRunning(self: *const L3) bool {
        return self.lifecycle.isRunning();
    }
};
