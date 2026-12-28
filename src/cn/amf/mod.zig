//! Access and Mobility Management Function (AMF) skeleton.

const std = @import("std");

const common = @import("common");
const lifecycle = common.lifecycle;
const types = common.types;

/// AMF runtime state.
pub const Amf = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    /// Background thread corresponding to O5G `AMF_Task`.
    worker: common.thread.Worker,
    plmn: types.PlmnId,
    ng_setup_done: bool = false,

    /// Initializes the AMF with the configured PLMN.
    pub fn init(plmn: types.PlmnId) lifecycle.Error!Amf {
        var self = Amf{
            .worker = common.thread.Worker.init("AMF_Task"),
            .plmn = plmn,
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops the AMF task and releases its resources.
    pub fn deinit(self: *Amf) void {
        self.worker.deinit();
        self.lifecycle.deinitialize();
        self.ng_setup_done = false;
    }

    /// Starts the AMF service and its `AMF_Task` OS thread.
    pub fn start(self: *Amf) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.worker.start();
    }

    /// Stops and joins the AMF task thread.
    pub fn stop(self: *Amf) lifecycle.Error!void {
        self.worker.stop();
        try self.lifecycle.stop();
        self.ng_setup_done = false;
    }

    /// Returns true when the AMF service is running.
    pub fn isRunning(self: *const Amf) bool {
        return self.lifecycle.isRunning();
    }

    /// Handles an NG Setup request from a gNB. The protocol encoding is left
    /// to the NGAP module; this method records the setup state.
    pub fn onNgSetupRequest(self: *Amf, gnb_id: u32) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        _ = gnb_id;
        self.ng_setup_done = true;
    }
};

test "amf lifecycle, worker thread and NG setup state" {
    const plmn = types.PlmnId{ .mcc = .{ 0, 0, 1 }, .mnc = .{ 0, 1 } };
    var amf = try Amf.init(plmn);
    defer amf.deinit();

    try std.testing.expectError(error.NotStarted, amf.onNgSetupRequest(1));
    try amf.start();
    try std.testing.expect(amf.worker.isRunning());
    try std.testing.expect(amf.worker.waitForTicks(2, 1000));

    try amf.onNgSetupRequest(1);
    try std.testing.expect(amf.ng_setup_done);
    try amf.stop();
    try std.testing.expect(!amf.ng_setup_done);
    try std.testing.expect(!amf.worker.isRunning());
}
