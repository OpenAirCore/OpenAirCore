//! RAN Layer 1 (PHY) skeleton.

const shared = @import("shared");
const lifecycle = shared.lifecycle;

pub const dl = @import("dl.zig");
pub const ul = @import("ul.zig");

/// Top-level RAN L1 object owning downlink and uplink processing.
pub const L1 = struct {
    lifecycle: lifecycle.Lifecycle = .{},
    /// Background thread corresponding to O5G `RAN_L1_Task`.
    worker: shared.thread.Worker,
    dl_instance: dl.L1Dl,
    ul_instance: ul.L1Ul,

    /// Initializes L1 and its downlink/uplink parts.
    pub fn init() lifecycle.Error!L1 {
        var self = L1{
            .worker = shared.thread.Worker.init("RAN_L1_Task"),
            .dl_instance = try dl.L1Dl.init(),
            .ul_instance = try ul.L1Ul.init(),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops the L1 task and releases L1 resources.
    pub fn deinit(self: *L1) void {
        self.worker.deinit();
        self.ul_instance.deinit();
        self.dl_instance.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts downlink, uplink and the `RAN_L1_Task` OS thread.
    pub fn start(self: *L1) lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.dl_instance.start();
        errdefer self.dl_instance.stop() catch {};
        try self.ul_instance.start();
        errdefer self.ul_instance.stop() catch {};
        try self.worker.start();
    }

    /// Stops and joins the L1 task, then stops downlink and uplink.
    pub fn stop(self: *L1) lifecycle.Error!void {
        self.worker.stop();
        try self.ul_instance.stop();
        try self.dl_instance.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when L1 is running.
    pub fn isRunning(self: *const L1) bool {
        return self.lifecycle.isRunning();
    }

    /// Runs one slot through both downlink and uplink processing.
    pub fn onSlot(self: *L1, slot: shared.types.SfnSlot) lifecycle.Error!void {
        if (!self.isRunning()) return error.NotStarted;
        try self.dl_instance.onSlot(slot);
        try self.ul_instance.onSlot(slot);
    }
};
