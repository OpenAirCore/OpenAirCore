const std = @import("std");
const testing = std.testing;
const fsm_mod = @import("fsm.zig");

const EventData = struct { d1: u32 = 1, d2: u32 = 2 };

fn handler(state_id: u32, event_id: u32, event_date: ?[*]u8, context: ?[*]u8) u32 {
    _ = event_id;
    _ = context;
    _ = state_id;
    if (event_date) |p| {
        const data: *EventData = @ptrCast(@alignCast(p));
        if (data.d1 == 1 and data.d2 == 2) return 1;
    }
    return 0;
}

fn only_zero(_: u32, _: u32, _: ?[*]u8, _: ?[*]u8) u32 {
    return 0;
}

test "fsm builder and handle event" {
    const allocator = testing.allocator;
    var fsm = fsm_mod.Fsm.init(allocator);
    defer fsm.deinit();

    _ = try fsm
        .addState(1)
        .addEvent(1, handler)
        .addTrans(0, 1)
        .addTrans(1, 2)
        .addState(2)
        .setDefault(only_zero)
        .addTrans(0, 3)
        .addState(3)
        .check();

    var inst = fsm.newInst();
    try testing.expectEqual(@as(u32, 1), inst.state());
    var data = EventData{};
    try inst.handleEvent(1, @ptrCast(&data), null);
    try testing.expectEqual(@as(u32, 2), inst.state());
    try inst.handleEvent(42, null, null);
    try testing.expectEqual(@as(u32, 3), inst.state());
    try testing.expectError(error.EventError, inst.handleEvent(99, null, null));
    inst.reset();
    try testing.expectEqual(@as(u32, 1), inst.state());
    try testing.expectError(error.EventError, inst.handleEvent(99, null, null));
}

test "fsm error handling" {
    const allocator = testing.allocator;
    const fsm = try testing.allocator.create(fsm_mod.Fsm);
    fsm.* = fsm_mod.Fsm.init(allocator);
    defer {
        fsm.deinit();
        allocator.destroy(fsm);
    }
    _ = fsm.addState(1);
    _ = fsm.addState(1); // duplicate state records an error
    try testing.expectError(error.CheckFail, fsm.check());
}
