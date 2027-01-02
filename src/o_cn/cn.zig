//! Core Network (CN) subsystem entry module.
//!
//! Mirrors the O5G `o5gcn` layout (AMF, SMF, UPF) while using Zig modules
//! and explicit lifecycle ownership.

const std = @import("std");
const common = @import("common");

pub const amf = @import("amf/mod.zig");
pub const smf = @import("smf/mod.zig");
pub const upf = @import("upf/mod.zig");

/// Core network configuration.
pub const Config = struct {
    plmn: common.types.PlmnId = .{ .mcc = .{ 0, 0, 1 }, .mnc = .{ 0, 1 } },
};

/// Top-level core network application context.
pub const Cn = struct {
    allocator: std.mem.Allocator,
    config: Config,
    lifecycle: common.lifecycle.Lifecycle = .{},
    amf_instance: amf.Amf,
    smf_instance: smf.Smf,
    upf_instance: upf.Upf,

    /// Initializes the CN and all of its network functions.
    pub fn init(allocator: std.mem.Allocator, config: Config) common.lifecycle.Error!Cn {
        var self = Cn{
            .allocator = allocator,
            .config = config,
            .amf_instance = try amf.Amf.init(config.plmn),
            .smf_instance = try smf.Smf.init(),
            .upf_instance = try upf.Upf.init(),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops any running CN tasks and releases all network functions.
    pub fn deinit(self: *Cn) void {
        self.upf_instance.deinit();
        self.smf_instance.deinit();
        self.amf_instance.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts all CN network functions and their task threads.
    pub fn start(self: *Cn) common.lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.amf_instance.start();
        errdefer self.amf_instance.stop() catch {};
        try self.smf_instance.start();
        errdefer self.smf_instance.stop() catch {};
        try self.upf_instance.start();
    }

    /// Stops and joins all CN task threads in reverse start order.
    pub fn stop(self: *Cn) common.lifecycle.Error!void {
        try self.upf_instance.stop();
        try self.smf_instance.stop();
        try self.amf_instance.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when the core network is running.
    pub fn isRunning(self: *const Cn) bool {
        return self.lifecycle.isRunning();
    }
};

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    var core = try Cn.init(allocator, .{});
    defer core.deinit();

    try core.start();
    defer core.stop() catch {};

    std.debug.print("OpenAirCore CN app ready (AMF/SMF/UPF)\n", .{});
}

test "cn manages amf/smf/upf lifecycle and real task threads" {
    var core = try Cn.init(std.testing.allocator, .{});
    defer core.deinit();

    try std.testing.expect(!core.isRunning());
    try core.start();
    try std.testing.expect(core.isRunning());
    try std.testing.expect(core.amf_instance.isRunning());
    try std.testing.expect(core.smf_instance.isRunning());
    try std.testing.expect(core.upf_instance.isRunning());

    try std.testing.expect(core.amf_instance.worker.waitForTicks(1, 1000));
    try std.testing.expect(core.smf_instance.worker.waitForTicks(1, 1000));
    try std.testing.expect(core.upf_instance.worker.waitForTicks(1, 1000));

    try core.stop();
    try std.testing.expect(!core.isRunning());
    try std.testing.expect(!core.amf_instance.worker.isRunning());
    try std.testing.expect(!core.smf_instance.worker.isRunning());
    try std.testing.expect(!core.upf_instance.worker.isRunning());

    // A stopped component can spawn fresh task threads on restart.
    try core.start();
    const amf_ticks = core.amf_instance.worker.tickCount();
    const smf_ticks = core.smf_instance.worker.tickCount();
    const upf_ticks = core.upf_instance.worker.tickCount();
    try std.testing.expect(core.amf_instance.worker.waitForTicks(amf_ticks + 1, 1000));
    try std.testing.expect(core.smf_instance.worker.waitForTicks(smf_ticks + 1, 1000));
    try std.testing.expect(core.upf_instance.worker.waitForTicks(upf_ticks + 1, 1000));
    try core.stop();
}

test {
    std.testing.refAllDecls(@This());
}
