//! User Plane Function (UPF) skeleton.

const std = @import("std");

const shared = @import("shared");
const lifecycle = shared.lifecycle;

/// UPF runtime state.
pub const Upf = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    /// Background thread corresponding to the O5G UPF task context.
    worker: shared.thread.Worker,
    active_bearers: u32 = 0,

    /// Initializes the UPF.
    pub fn init() lifecycle.Error!Upf {
        var self = Upf{
            .worker = shared.thread.Worker.init("UPF_Task"),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops the UPF task and releases resources.
    pub fn deinit(self: *Upf) void {
        self.worker.deinit();
        self.lifecycle.deinitialize();
        self.active_bearers = 0;
    }

    /// Starts the UPF service and its `UPF_Task` OS thread.
    pub fn start(self: *Upf) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.worker.start();
    }

    /// Stops and joins the UPF task thread.
    pub fn stop(self: *Upf) lifecycle.Error!void {
        self.worker.stop();
        try self.lifecycle.stop();
        self.active_bearers = 0;
    }

    /// Returns true when the UPF service is running.
    pub fn isRunning(self: *const Upf) bool {
        return self.lifecycle.isRunning();
    }

    /// Activates a user-plane bearer. GTP-U forwarding is added in a later
    /// implementation step.
    pub fn activateBearer(self: *Upf) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        self.active_bearers +%= 1;
    }
};

test "upf worker thread tracks active bearers" {
    var upf = try Upf.init();
    defer upf.deinit();

    try std.testing.expectError(error.NotStarted, upf.activateBearer());
    try upf.start();
    try std.testing.expect(upf.worker.waitForTicks(2, 1000));
    try upf.activateBearer();
    try std.testing.expectEqual(@as(u32, 1), upf.active_bearers);
    try upf.stop();
    try std.testing.expectEqual(@as(u32, 0), upf.active_bearers);
    try std.testing.expect(!upf.worker.isRunning());
}
