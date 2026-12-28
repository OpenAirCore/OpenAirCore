const std = @import("std");
const testing = std.testing;
const thread_pool = @import("thread_pool.zig");

var tp_counter = std.atomic.Value(u32).init(0);

fn taskIncCounter(arg: ?*anyopaque) void {
    _ = arg;
    _ = tp_counter.fetchAdd(1, .monotonic);
}

test "thread pool drains tasks" {
    const allocator = testing.allocator;
    tp_counter.store(0, .monotonic);
    try testing.expectError(error.InvalidParameter, thread_pool.ThreadPool.init(allocator, 0, 8));
    try testing.expectError(error.InvalidParameter, thread_pool.ThreadPool.init(allocator, 2, 0));

    var pool = try thread_pool.ThreadPool.init(allocator, 4, 256);
    try testing.expectEqual(@as(u32, 0), pool.pending());
    var i: u32 = 0;
    while (i < 100) : (i += 1) try pool.push(taskIncCounter, null);
    pool.deinit();
    try testing.expectEqual(@as(u32, 100), tp_counter.load(.monotonic));
}
