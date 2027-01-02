//! Session Management Function (SMF) skeleton.

const std = @import("std");

const shared = @import("shared");
const lifecycle = shared.lifecycle;

/// SMF runtime state.
pub const Smf = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    /// Background thread corresponding to the O5G SMF task context.
    worker: shared.thread.Worker,
    next_session_id: u32 = 1,

    /// Initializes the SMF.
    pub fn init() lifecycle.Error!Smf {
        var self = Smf{
            .worker = shared.thread.Worker.init("SMF_Task"),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops the SMF task and releases resources.
    pub fn deinit(self: *Smf) void {
        self.worker.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts the SMF service and its `SMF_Task` OS thread.
    pub fn start(self: *Smf) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.worker.start();
    }

    /// Stops and joins the SMF task thread.
    pub fn stop(self: *Smf) lifecycle.Error!void {
        self.worker.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when the SMF service is running.
    pub fn isRunning(self: *const Smf) bool {
        return self.lifecycle.isRunning();
    }

    /// Allocates a new PDU session identifier. Actual session context and
    /// N4/PFCP interaction will be implemented by the session layer.
    pub fn allocatePduSession(self: *Smf) lifecycle.Error!u32 {
        if (!self.isRunning()) return error.NotStarted;
        const session_id = self.next_session_id;
        self.next_session_id +%= 1;
        return session_id;
    }
};

test "smf worker thread allocates session ids while running" {
    var smf = try Smf.init();
    defer smf.deinit();

    try std.testing.expectError(error.NotStarted, smf.allocatePduSession());
    try smf.start();
    try std.testing.expect(smf.worker.waitForTicks(2, 1000));
    try std.testing.expectEqual(@as(u32, 1), try smf.allocatePduSession());
    try std.testing.expectEqual(@as(u32, 2), try smf.allocatePduSession());
    try smf.stop();
    try std.testing.expect(!smf.worker.isRunning());
}
