const std = @import("std");
const testing = std.testing;
const simple_ring_buffer = @import("simple_ring_buffer.zig");

test "simple ring buffer basics and batching" {
    const allocator = testing.allocator;
    try testing.expectError(error.DataNumIsNotPow2, simple_ring_buffer.SimpleRingBuffer.init(allocator, .{ .data_num = 3, .data_size = 4 }));
    try testing.expectError(error.DataSizeIsZero, simple_ring_buffer.SimpleRingBuffer.init(allocator, .{ .data_num = 4, .data_size = 0 }));

    var rb = try simple_ring_buffer.SimpleRingBuffer.init(allocator, .{ .type = .none, .data_num = 8, .data_size = 5 });
    defer rb.deinit();
    try testing.expect(rb.empty());
    try testing.expectEqual(@as(u32, 0), rb.count());

    var in_val: [5]u8 = .{ 1, 2, 3, 4, 5 };
    var out_val: [5]u8 = @splat(0);
    try rb.put(&in_val, in_val.len);
    try testing.expectEqual(@as(u32, 1), rb.count());
    try testing.expectEqual(@as(u32, 7), rb.free_count());
    try rb.get(&out_val, out_val.len);
    try testing.expectEqualSlices(u8, &in_val, &out_val);
    try testing.expect(rb.empty());

    // zero-copy request lifecycle
    const chunk = rb.writeRequest(5).?;
    try testing.expect(rb.writeRequest(5) == null);
    @memcpy(chunk[0..5], &in_val);
    rb.writeProduce(chunk);
    var size: u32 = 0;
    const rchunk = rb.readRequest(&size).?;
    try testing.expectEqual(@as(u32, 5), size);
    try testing.expect(rb.readRequest(&size) == null);
    rb.readConsume(rchunk);
    try testing.expectEqual(@as(u32, 0), rb.count());

    try rb.put(&in_val, in_val.len);
    var tiny: [1]u8 = undefined;
    try testing.expectError(error.GetFail, rb.get(&tiny, 1));
    try testing.expectEqual(@as(u32, 1), rb.count());
    var out2: [5]u8 = undefined;
    try rb.get(&out2, 5);
    try testing.expectEqualSlices(u8, &in_val, &out2);

    // batch put/get with wrap-around, compact stride
    var items: [128]u8 = undefined;
    for (&items, 0..) |*b, idx| b.* = @intCast(idx);
    var got_items: [128]u8 = @splat(0);
    // shift write index by putting and consuming 6 elements
    var k: u32 = 0;
    while (k < 6) : (k += 1) {
        var one: [5]u8 = @splat(@intCast(k));
        try rb.put(&one, one.len);
        var one_out: [5]u8 = undefined;
        try rb.get(&one_out, one_out.len);
    }
    const put_n = try rb.batch_put(&items, 10, 5);
    try testing.expectEqual(@as(u32, 8), put_n);
    try testing.expectEqual(@as(u32, 8), rb.count());
    const get_n = try rb.batch_get(&got_items, 10, 5);
    try testing.expectEqual(@as(u32, 8), get_n);
    try testing.expectEqualSlices(u8, items[0 .. 8 * 5], got_items[0 .. 8 * 5]);
    try testing.expectEqual(@as(u32, 0), rb.count());
}

test "simple ring buffer iterate" {
    const allocator = testing.allocator;
    var rb = try simple_ring_buffer.SimpleRingBuffer.init(allocator, .{ .type = .none, .data_num = 4, .data_size = 4 });
    defer rb.deinit();
    var i: u32 = 0;
    while (i < 3) : (i += 1) {
        var v = i + 10;
        try rb.put(@ptrCast(&v), 4);
    }
    var it = rb.iterate();
    var count: u32 = 0;
    while (it.has_more()) : (count += 1) {
        var size: u32 = 0;
        const p = it.next(&size).?;
        try testing.expectEqual(@as(u32, 4), size);
        const v: *u32 = @ptrCast(@alignCast(p));
        try testing.expectEqual(@as(u32, 10 + count), v.*);
    }
    try testing.expectEqual(@as(u32, 3), count);
}

fn srb_producer(rb: *simple_ring_buffer.SimpleRingBuffer, count: u32) void {
    var i: u32 = 0;
    while (i < count) {
        var v = i;
        rb.put(@ptrCast(&v), 4) catch {
            std.Thread.yield() catch {};
            continue;
        };
        i += 1;
    }
}

var srb_got = std.atomic.Value(u32).init(0);

fn srb_consumer_check(rb: *simple_ring_buffer.SimpleRingBuffer, count: u32) void {
    var expect: u32 = 0;
    while (expect < count) {
        var v: u32 = 0;
        rb.get(@ptrCast(&v), 4) catch {
            std.Thread.yield() catch {};
            continue;
        };
        if (v != expect) {
            @panic("simple ring buffer ordering error");
        }
        expect += 1;
    }
    srb_got.store(expect, .monotonic);
}

test "simple ring buffer concurrent spsc" {
    const allocator = testing.allocator;
    var rb = try simple_ring_buffer.SimpleRingBuffer.init(allocator, .{ .type = .spsc, .data_num = 64, .data_size = 4 });
    defer rb.deinit();
    const total: u32 = 20000;
    const p = try std.Thread.spawn(.{}, srb_producer, .{ &rb, total });
    const c = try std.Thread.spawn(.{}, srb_consumer_check, .{ &rb, total });
    p.join();
    c.join();
    try testing.expectEqual(total, srb_got.load(.monotonic));
    try testing.expectEqual(@as(u32, 0), rb.count());
}
