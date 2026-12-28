const std = @import("std");
const testing = std.testing;
const wheel_timer = @import("wheel_timer.zig");

const TimerCtx = struct {
    calls: u32 = 0,
    timer: ?*wheel_timer.Timer = null,
    stop_after: u32 = 0,
};

fn timerCb(arg: ?*anyopaque) void {
    const ctx: *TimerCtx = @ptrCast(@alignCast(arg.?));
    ctx.calls += 1;
    if (ctx.stop_after > 0 and ctx.calls >= ctx.stop_after) {
        if (ctx.timer) |timer| {
            // self stop via callback is supported through the callback's timer pointer
            timer.state = .stop;
        }
    }
}

test "wheel timer once loop and carry" {
    const allocator = testing.allocator;
    var wheel = try wheel_timer.WheelTimer.init(allocator, "test", 8);
    defer wheel.deinit();

    const timer = try wheel.createTimer();
    defer wheel.destroyTimer(timer);
    var ctx = TimerCtx{ .timer = timer };
    try wheel.startTimer(timer, timerCb, &ctx, .once, 9);
    wheel.run(8);
    try testing.expectEqual(@as(u32, 0), ctx.calls);
    wheel.run(1);
    try testing.expectEqual(@as(u32, 1), ctx.calls);
    try testing.expectEqual(.timeout, timer.state);

    const loop_timer = try wheel.createTimer();
    defer wheel.destroyTimer(loop_timer);
    var loop_ctx = TimerCtx{ .timer = loop_timer, .stop_after = 2 };
    try wheel.startTimer(loop_timer, timerCb, &loop_ctx, .loop, 10);
    wheel.run(10);
    try testing.expectEqual(@as(u32, 1), loop_ctx.calls);
    wheel.run(10);
    try testing.expectEqual(@as(u32, 2), loop_ctx.calls);
    try testing.expectEqual(.stop, loop_timer.state);
}
