const std = @import("std");
const testing = std.testing;
const poller = @import("poller.zig");

var timeout_calls: u32 = 0;

fn timeoutCb(data: ?*anyopaque) void {
    _ = data;
    timeout_calls += 1;
}

fn eventCb(_: poller.Event, _: i32, _: ?*anyopaque) void {}

test "poller timeout and parameter validation" {
    const allocator = testing.allocator;
    var p = try poller.Poller.init(allocator, 4);
    defer p.deinit();

    try testing.expectError(error.InvalidParameter, p.add(-1, .in, eventCb, null));
    try testing.expectError(error.NotFound, p.rmvPollFd(99));
    p.addTimeOutHandle(timeoutCb, null);
    timeout_calls = 0;
    const got = try p.poll(0);
    try testing.expectEqual(@as(usize, 0), got);
    try testing.expectEqual(@as(u32, 1), timeout_calls);
    p.rmvTimeOutHandle();
    _ = try p.poll(0);
    try testing.expectEqual(@as(u32, 1), timeout_calls);
}
