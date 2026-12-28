const std = @import("std");
const testing = std.testing;
const fix_ring_buffer = @import("fix_ring_buffer.zig");

test "fix ring buffer validation and lifecycle" {
    const allocator = testing.allocator;
    try testing.expectError(error.DataNumIsNotPow2, fix_ring_buffer.FixRingBuffer.init(allocator, .{ .data_num = 3, .data_size = 4 }));
    try testing.expectError(error.DataNumIsNotPow2, fix_ring_buffer.FixRingBuffer.init(allocator, .{ .data_num = 0, .data_size = 4 }));

    var rb = try fix_ring_buffer.FixRingBuffer.init(allocator, .{ .type = .none, .data_num = 4, .data_size = 8 });
    defer rb.deinit();
    try testing.expectEqual(@as(u32, 0), rb.count());
    try testing.expect(rb.isEmpty());
    var value: u32 = 11;
    var out: u32 = 0;
    try rb.put(@ptrCast(&value), @sizeOf(u32));
    try testing.expectEqual(@as(u32, 1), rb.count());
    const size: u32 = @sizeOf(u32);
    try rb.get(@ptrCast(&out), size);
    try testing.expectEqual(@as(u32, 11), out);
    try testing.expectEqual(@as(u32, 0), rb.count());
}

test "fix ring buffer zero-copy state validation" {
    const allocator = testing.allocator;
    var rb = try fix_ring_buffer.FixRingBuffer.init(allocator, .{ .type = .none, .data_num = 1, .data_size = 8 });
    defer rb.deinit();

    var value: u32 = 0x12345678;
    const chunk = rb.writeRequest(@sizeOf(u32)).?;
    @memcpy(chunk[0..@sizeOf(u32)], std.mem.asBytes(&value));
    try testing.expectError(error.GetFail, rb.get(@ptrCast(&value), @sizeOf(u32)));
    rb.writeProduce(chunk);
    try testing.expectEqual(@as(u32, 1), rb.count());
    rb.writeProduce(chunk);
    try testing.expectEqual(@as(u32, 1), rb.count());

    var out: u32 = 0;
    var size: u32 = @sizeOf(u32);
    const rchunk = rb.readRequest(&size).?;
    try testing.expectEqual(@as(u32, @sizeOf(u32)), size);
    @memcpy(std.mem.asBytes(&out), rchunk[0..@sizeOf(u32)]);
    try testing.expectEqual(value, out);
    rb.writeProduce(rchunk);
    try testing.expectEqual(@as(u32, 1), rb.count());
    rb.readConsume(rchunk);
    try testing.expectEqual(@as(u32, 0), rb.count());
    rb.readConsume(rchunk);
    try testing.expectEqual(@as(u32, 0), rb.count());

    var small: [1]u8 = undefined;
    var putval: [8]u8 = @splat(0x5a);
    try rb.put(&putval, putval.len);
    try testing.expectError(error.GetFail, rb.get(&small, small.len));
    try testing.expectEqual(@as(u32, 0), rb.count());
    try rb.put(&putval, putval.len);
    var out2: [8]u8 = undefined;
    try rb.get(&out2, out2.len);
    try testing.expectEqualSlices(u8, &putval, &out2);
}

var frb_wr_count = std.atomic.Value(u32).init(0);
var frb_rd_count = std.atomic.Value(u32).init(0);

fn frb_producer(rb: *fix_ring_buffer.FixRingBuffer, total: u32) void {
    var i: u32 = 0;
    while (i < total) {
        var v = i;
        rb.put(@ptrCast(&v), @sizeOf(u32)) catch {
            std.Thread.yield() catch {};
            continue;
        };
        _ = frb_wr_count.fetchAdd(1, .monotonic);
        i += 1;
    }
}

fn frb_consumer(rb: *fix_ring_buffer.FixRingBuffer, total: u32) void {
    var got: u32 = 0;
    while (got < total) {
        var v: u32 = 0;
        rb.get(@ptrCast(&v), @sizeOf(u32)) catch {
            std.Thread.yield() catch {};
            continue;
        };
        got += 1;
        _ = frb_rd_count.fetchAdd(1, .monotonic);
    }
}

test "fix ring buffer concurrent spsc and mpmc" {
    const allocator = testing.allocator;
    frb_wr_count.store(0, .monotonic);
    frb_rd_count.store(0, .monotonic);
    {
        var rb = try fix_ring_buffer.FixRingBuffer.init(allocator, .{ .type = .spsc, .data_num = 64, .data_size = 4 });
        defer rb.deinit();
        const total: u32 = 20000;
        const p = try std.Thread.spawn(.{}, frb_producer, .{ &rb, total });
        const c = try std.Thread.spawn(.{}, frb_consumer, .{ &rb, total });
        p.join();
        c.join();
        try testing.expectEqual(total, frb_wr_count.load(.monotonic));
        try testing.expectEqual(total, frb_rd_count.load(.monotonic));
        try testing.expectEqual(@as(u32, 0), rb.count());
    }
    frb_wr_count.store(0, .monotonic);
    frb_rd_count.store(0, .monotonic);
    {
        var rb = try fix_ring_buffer.FixRingBuffer.init(allocator, .{ .type = .mpmc, .data_num = 64, .data_size = 4 });
        defer rb.deinit();
        const per: u32 = 3000;
        const total: u32 = per * 2;
        var ps: [2]std.Thread = undefined;
        var cs: [2]std.Thread = undefined;
        for (&ps) |*t| t.* = try std.Thread.spawn(.{}, frb_producer, .{ &rb, per });
        for (&cs) |*t| t.* = try std.Thread.spawn(.{}, frb_consumer, .{ &rb, per });
        for (ps) |t| t.join();
        for (cs) |t| t.join();
        try testing.expectEqual(total, frb_wr_count.load(.monotonic));
        try testing.expectEqual(total, frb_rd_count.load(.monotonic));
        try testing.expectEqual(@as(u32, 0), rb.count());
    }
}
