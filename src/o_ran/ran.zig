//! Radio Access Network (RAN) subsystem entry module.
//!
//! Mirrors the O5G `o5gran` split into L1, L2, L3 and local-core message
//! definitions, using Zig modules, explicit ownership and OS task threads.

const std = @import("std");
const shared = @import("shared");

pub const l1 = @import("l1/mod.zig");
pub const l2 = @import("l2/mod.zig");
pub const l3 = @import("l3/mod.zig");
pub const ran_shared = @import("shared/mod.zig");

/// RAN configuration.
pub const Config = struct {
    node_id: shared.types.NodeId = 1,
    cell_id: shared.types.CellId = 1,
    plmn: shared.types.PlmnId = .{ .mcc = .{ 0, 0, 1 }, .mnc = .{ 0, 1 } },
};

/// Top-level RAN application context.
pub const Ran = struct {
    allocator: std.mem.Allocator,
    config: Config,
    lifecycle: shared.lifecycle.Lifecycle = .{},
    l1_instance: l1.L1,
    l2_instance: l2.L2,
    l3_instance: l3.L3,

    /// Initializes RAN and all protocol layers.
    pub fn init(allocator: std.mem.Allocator, config: Config) shared.lifecycle.Error!Ran {
        var self = Ran{
            .allocator = allocator,
            .config = config,
            .l1_instance = try l1.L1.init(),
            .l2_instance = try l2.L2.init(),
            .l3_instance = try l3.L3.init(config.node_id, config.cell_id),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops any running RAN tasks and releases RAN resources.
    pub fn deinit(self: *Ran) void {
        self.l3_instance.deinit();
        self.l2_instance.deinit();
        self.l1_instance.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts L3, L2 and L1 task threads in stack order.
    pub fn start(self: *Ran) shared.lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.l3_instance.start();
        errdefer self.l3_instance.stop() catch {};
        try self.l2_instance.start();
        errdefer self.l2_instance.stop() catch {};
        try self.l1_instance.start();
    }

    /// Stops and joins L1, L2 and L3 task threads in reverse order.
    pub fn stop(self: *Ran) shared.lifecycle.Error!void {
        try self.l1_instance.stop();
        try self.l2_instance.stop();
        try self.l3_instance.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when the RAN is running.
    pub fn isRunning(self: *const Ran) bool {
        return self.lifecycle.isRunning();
    }
};

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    var ran_app = try Ran.init(allocator, .{});
    defer ran_app.deinit();

    try ran_app.start();
    defer ran_app.stop() catch {};

    std.debug.print("OpenAirCore RAN app ready (L1/L2/L3)\n", .{});
}

test "ran initializes and runs all protocol layers with real threads" {
    var ran = try Ran.init(std.testing.allocator, .{});
    defer ran.deinit();

    try std.testing.expect(!ran.isRunning());
    try ran.start();
    try std.testing.expect(ran.isRunning());
    try std.testing.expect(ran.l1_instance.isRunning());
    try std.testing.expect(ran.l2_instance.isRunning());
    try std.testing.expect(ran.l3_instance.isRunning());

    const workers = [_]*const shared.thread.Worker{
        &ran.l1_instance.worker,
        &ran.l2_instance.l1_interface.ul_worker,
        &ran.l2_instance.l1_interface.dl_worker,
        &ran.l2_instance.l3_interface.worker,
        &ran.l2_instance.scheduler_instance.sched_worker,
        &ran.l2_instance.scheduler_instance.alg_worker,
        &ran.l2_instance.ul_hi_worker,
        &ran.l2_instance.dl_hi_worker,
        &ran.l2_instance.ul_lo_worker,
        &ran.l2_instance.dl_lo_worker,
        &ran.l3_instance.worker,
    };
    for (workers) |worker| {
        try std.testing.expect(worker.waitForTicks(2, 1000));
    }

    var slot = shared.types.SfnSlot{ .sfn = 0, .slot = 0 };
    try ran.l1_instance.onSlot(slot);
    slot.advance(20);
    try std.testing.expectEqual(@as(u32, 1), ran.l1_instance.dl_instance.processed_slots);
    try std.testing.expectEqual(@as(u32, 1), ran.l1_instance.ul_instance.processed_slots);

    try ran.stop();
    try std.testing.expect(!ran.isRunning());
    for (workers) |worker| {
        try std.testing.expect(!worker.isRunning());
    }
}

test "ran FAPI adapter keeps last slot indication" {
    var ran = try Ran.init(std.testing.allocator, .{});
    defer ran.deinit();
    try ran.start();
    defer ran.stop() catch {};

    const indication = shared.fapi.SlotIndication{ .sfn = 42, .slot = 7 };
    try ran.l2_instance.l1_interface.onSlotIndication(indication);
    const last = ran.l2_instance.l1_interface.last_slot_indication orelse unreachable;
    try std.testing.expectEqual(@as(u16, 42), last.sfn);
    try std.testing.expectEqual(@as(u16, 7), last.slot);
}

test {
    std.testing.refAllDecls(@This());
}
