//! RAN L2-L3 interface adapter skeleton.
//!
//! Owns the O5G `RAN_L2_L3I_Task` thread that exchanges control messages
//! between RAN L2 and L3.

const shared = @import("shared");
const lifecycle = shared.lifecycle;

/// L2-side adapter for L3 configuration and control messages.
pub const L3Interface = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    worker: shared.thread.Worker,

    /// Initializes the L3 interface.
    pub fn init() lifecycle.Error!L3Interface {
        var self = L3Interface{
            .worker = shared.thread.Worker.init("RAN_L2_L3I_Task"),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops the L3 interface task and releases resources.
    pub fn deinit(self: *L3Interface) void {
        self.worker.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts the `RAN_L2_L3I_Task` OS thread.
    pub fn start(self: *L3Interface) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.worker.start();
    }

    /// Stops and joins the L3 interface task.
    pub fn stop(self: *L3Interface) lifecycle.Error!void {
        self.worker.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when the L3 interface is running.
    pub fn isRunning(self: *const L3Interface) bool {
        return self.lifecycle.isRunning();
    }
};
