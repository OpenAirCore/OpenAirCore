//! User Equipment (UE) subsystem entry module.
//!
//! Mirrors the O5G `o5gue` split into L1, L2, L3, NAS and local-core message
//! definitions, using Zig modules, explicit ownership and OS task threads.

const std = @import("std");
const shared = @import("shared");

pub const l1 = @import("l1/mod.zig");
pub const l2 = @import("l2/mod.zig");
pub const l3 = @import("l3/mod.zig");
pub const ue_shared = @import("shared/mod.zig");
pub const nas = @import("nas/mod.zig");

/// UE configuration.
pub const Config = struct {
    ue_id: shared.types.UeId = 1,
};

/// Top-level UE application context.
pub const Ue = struct {
    allocator: std.mem.Allocator,
    config: Config,
    lifecycle: shared.lifecycle.Lifecycle = .{},
    l1_instance: l1.L1,
    l2_instance: l2.L2,
    l3_instance: l3.L3,
    nas_instance: nas.Nas,

    /// Initializes the UE and all protocol layers.
    pub fn init(allocator: std.mem.Allocator, config: Config) shared.lifecycle.Error!Ue {
        var self = Ue{
            .allocator = allocator,
            .config = config,
            .l1_instance = try l1.L1.init(),
            .l2_instance = try l2.L2.init(),
            .l3_instance = try l3.L3.init(),
            .nas_instance = try nas.Nas.init(),
        };
        try self.lifecycle.initialize();
        return self;
    }

    /// Stops any running UE tasks and releases UE resources.
    pub fn deinit(self: *Ue) void {
        self.nas_instance.deinit();
        self.l3_instance.deinit();
        self.l2_instance.deinit();
        self.l1_instance.deinit();
        self.lifecycle.deinitialize();
    }

    /// Starts UE layers and task threads in stack order.
    pub fn start(self: *Ue) shared.lifecycle.Error!void {
        try self.lifecycle.start();
        errdefer self.lifecycle.stop() catch {};
        try self.nas_instance.start();
        errdefer self.nas_instance.stop() catch {};
        try self.l3_instance.start();
        errdefer self.l3_instance.stop() catch {};
        try self.l2_instance.start();
        errdefer self.l2_instance.stop() catch {};
        try self.l1_instance.start();
    }

    /// Stops and joins UE task threads in reverse stack order.
    pub fn stop(self: *Ue) shared.lifecycle.Error!void {
        try self.l1_instance.stop();
        try self.l2_instance.stop();
        try self.l3_instance.stop();
        try self.nas_instance.stop();
        try self.lifecycle.stop();
    }

    /// Returns true when the UE is running.
    pub fn isRunning(self: *const Ue) bool {
        return self.lifecycle.isRunning();
    }
};

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    var ue_app = try Ue.init(allocator, .{});
    defer ue_app.deinit();

    try ue_app.start();
    defer ue_app.stop() catch {};

    std.debug.print("OpenAirCore UE app ready (L1/L2/L3/NAS)\n", .{});
}

test "ue initializes and runs all protocol layers with real threads" {
    var ue = try Ue.init(std.testing.allocator, .{});
    defer ue.deinit();

    try std.testing.expect(!ue.isRunning());
    try ue.start();
    try std.testing.expect(ue.isRunning());
    try std.testing.expect(ue.l1_instance.isRunning());
    try std.testing.expect(ue.l2_instance.isRunning());
    try std.testing.expect(ue.l3_instance.isRunning());
    try std.testing.expect(ue.nas_instance.isRunning());

    const workers = [_]*const shared.thread.Worker{
        &ue.l1_instance.worker,
        &ue.l2_instance.ul_worker,
        &ue.l2_instance.dl_worker,
        &ue.l2_instance.l1_interface.ul_worker,
        &ue.l2_instance.l1_interface.dl_worker,
        &ue.l2_instance.l3_interface.worker,
        &ue.l3_instance.worker,
        &ue.nas_instance.worker,
    };
    for (workers) |worker| {
        try std.testing.expect(worker.waitForTicks(2, 1000));
    }

    const slot = shared.types.SfnSlot{ .sfn = 1, .slot = 2 };
    try ue.l1_instance.onSlot(slot);
    try std.testing.expectEqual(@as(u32, 1), ue.l1_instance.dl_instance.processed_slots);
    try std.testing.expectEqual(@as(u32, 1), ue.l1_instance.ul_instance.processed_slots);

    try ue.l3_instance.ue_manager_instance.onCellSearchSuccess();
    try std.testing.expect(ue.l3_instance.ue_manager_instance.cell_search_done);
    try ue.nas_instance.onRegistrationAccept();
    try std.testing.expect(ue.nas_instance.registered);

    try ue.stop();
    try std.testing.expect(!ue.isRunning());
    for (workers) |worker| {
        try std.testing.expect(!worker.isRunning());
    }
}

test "ue L2 FAPI adapter stores slot indication" {
    var ue = try Ue.init(std.testing.allocator, .{});
    defer ue.deinit();
    try ue.start();
    defer ue.stop() catch {};

    const indication = shared.fapi.SlotIndication{ .sfn = 3, .slot = 4 };
    try ue.l2_instance.l1_interface.onSlotIndication(indication);
    const last = ue.l2_instance.l1_interface.last_slot_indication orelse unreachable;
    try std.testing.expectEqual(@as(u16, 3), last.sfn);
    try std.testing.expectEqual(@as(u16, 4), last.slot);
}

test {
    std.testing.refAllDecls(@This());
}
