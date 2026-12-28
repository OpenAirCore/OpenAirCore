const std = @import("std");
const testing = std.testing;
const var_ring_buffer = @import("var_ring_buffer.zig");

test "var ring buffer variable sizes and wrap" {
    const allocator = testing.allocator;
    var rb = try var_ring_buffer.VarRingBuffer.init(allocator, .{ .type = .none, .buff_size = 256 });
    defer rb.deinit();

    var seed: u32 = 1;
    var loop: u32 = 0;
    while (loop < 500) : (loop += 1) {
        seed = seed *% 1664525 +% 1013904223;
        const len: u32 = (seed % 60) + 1;
        var src: [64]u8 = undefined;
        var i: u32 = 0;
        while (i < len) : (i += 1) src[i] = @intCast((loop + i) & 0xff);
        rb.put(&src, len) catch {
            var dst: [64]u8 = undefined;
            try rb.get(&dst, dst.len);
            try testing.expectEqual(@as(u32, 0), rb.count());
            continue;
        };
        if (rb.count() > 0) {
            var dst: [64]u8 = undefined;
            var sz: u32 = 0;
            while (sz < 64) : (sz += 1) {
                if (rb.count() == 0) break;
                const req: u32 = @min(@as(u32, @intCast((seed % 40) + 1)), 64);
                if (req <= 0) break;
                const got = rb.get(&dst, req) catch break;
                _ = got;
                break;
            }
            if (rb.count() > 0) {
                var dst2: [64]u8 = undefined;
                try rb.get(&dst2, 64);
            }
        }
    }
    while (rb.count() > 0) {
        var dst: [64]u8 = undefined;
        try rb.get(&dst, 64);
    }
    try testing.expectEqual(@as(u32, 0), rb.count());
}

test "var ring buffer zero-copy and get too small consumes" {
    const allocator = testing.allocator;
    var rb = try var_ring_buffer.VarRingBuffer.init(allocator, .{ .type = .none, .buff_size = 512 });
    defer rb.deinit();

    var payload: [48]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @intCast(i);
    try rb.put(&payload, payload.len);
    try testing.expectEqual(@as(u32, 1), rb.count());
    var small: [8]u8 = undefined;
    try testing.expectError(error.GetFail, rb.get(&small, small.len));
    try testing.expectEqual(@as(u32, 0), rb.count());

    // ring remains usable
    try rb.put(&payload, payload.len);
    var out: [64]u8 = undefined;
    try rb.get(&out, out.len);
    try testing.expectEqualSlices(u8, &payload, out[0..payload.len]);

    // duplicate produce/consume are ignored
    const chunk = rb.writeRequest(12).?;
    rb.writeProduce(chunk);
    rb.writeProduce(chunk);
    try testing.expectEqual(@as(u32, 1), rb.count());
    var sz: u32 = 0;
    const rchunk = rb.readRequest(&sz).?;
    try testing.expectEqual(@as(u32, 12), sz);
    rb.writeProduce(rchunk);
    rb.readConsume(rchunk);
    rb.readConsume(rchunk);
    try testing.expectEqual(@as(u32, 0), rb.count());
}

fn vrb_producer(rb: *var_ring_buffer.VarRingBuffer, total: u32, seq_base: u32) void {
    var i: u32 = 0;
    while (i < total) {
        var v: u32 = seq_base +% i;
        rb.put(@ptrCast(&v), 4) catch {
            std.Thread.yield() catch {};
            continue;
        };
        i += 1;
    }
}

test "var ring buffer spsc concurrent" {
    const allocator = testing.allocator;
    var rb = try var_ring_buffer.VarRingBuffer.init(allocator, .{ .type = .spsc, .buff_size = 1024 });
    defer rb.deinit();
    const total: u32 = 10000;
    const p = try std.Thread.spawn(.{}, vrb_producer, .{ &rb, total, 0 });
    var got: u32 = 0;
    while (got < total) {
        var v: u32 = 0;
        rb.get(@ptrCast(&v), 4) catch {
            std.Thread.yield() catch {};
            continue;
        };
        try testing.expectEqual(got, v);
        got += 1;
    }
    p.join();
    try testing.expectEqual(@as(u32, 0), rb.count());
}

test "var ring buffer mpsc concurrent" {
    const allocator = testing.allocator;
    var rb = try var_ring_buffer.VarRingBuffer.init(allocator, .{ .type = .mpsc, .buff_size = 1024 });
    defer rb.deinit();
    const per: u32 = 1000;
    var ps: [4]std.Thread = undefined;
    var i: u32 = 0;
    while (i < 4) : (i += 1) ps[i] = try std.Thread.spawn(.{}, vrb_producer, .{ &rb, per, i * per });
    var got: u32 = 0;
    const total = per * 4;
    var seen = try allocator.alloc(bool, total);
    defer allocator.free(seen);
    @memset(seen, false);
    while (got < total) {
        var v: u32 = 0;
        rb.get(@ptrCast(&v), 4) catch {
            std.Thread.yield() catch {};
            continue;
        };
        if (v < total and !seen[v]) {
            seen[v] = true;
        } else {
            @panic("duplicate or out of range value from mpsc var ring buffer");
        }
        got += 1;
    }
    for (ps) |t| t.join();
    try testing.expectEqual(@as(u32, 0), rb.count());
}

const VrbMpmcCtx = struct {
    rb: *var_ring_buffer.VarRingBuffer,
    base: u32,
    per: u32,
    total: u32,
    seen: []std.atomic.Value(bool),
    consumed: *std.atomic.Value(u32),
};

fn vrb_mpmc_producer(ctx: *VrbMpmcCtx) void {
    var i: u32 = 0;
    while (i < ctx.per) {
        var v: u32 = ctx.base + i;
        ctx.rb.put(@ptrCast(&v), 4) catch {
            std.Thread.yield() catch {};
            continue;
        };
        i += 1;
    }
}

fn vrb_mpmc_consumer(ctx: *VrbMpmcCtx) void {
    while (true) {
        if (ctx.consumed.load(.acquire) >= ctx.total) return;
        var v: u32 = 0;
        ctx.rb.get(@ptrCast(&v), 4) catch {
            std.Thread.yield() catch {};
            continue;
        };
        if (v >= ctx.total) @panic("out of range value from mpmc var ring buffer");
        if (ctx.seen[v].swap(true, .monotonic)) @panic("duplicate value from mpmc var ring buffer");
        _ = ctx.consumed.fetchAdd(1, .release);
    }
}

test "var ring buffer mpmc concurrent" {
    const allocator = testing.allocator;
    var rb = try var_ring_buffer.VarRingBuffer.init(allocator, .{ .type = .mpmc, .buff_size = 256 });
    defer rb.deinit();

    const per: u32 = 2000;
    const total: u32 = per * 2;
    const seen = try allocator.alloc(std.atomic.Value(bool), total);
    defer allocator.free(seen);
    for (seen) |*s| s.* = std.atomic.Value(bool).init(false);
    var consumed = std.atomic.Value(u32).init(0);

    var ctxs = [4]VrbMpmcCtx{
        .{ .rb = &rb, .base = 0, .per = per, .total = total, .seen = seen, .consumed = &consumed },
        .{ .rb = &rb, .base = per, .per = per, .total = total, .seen = seen, .consumed = &consumed },
        .{ .rb = &rb, .base = 0, .per = 0, .total = total, .seen = seen, .consumed = &consumed },
        .{ .rb = &rb, .base = 0, .per = 0, .total = total, .seen = seen, .consumed = &consumed },
    };
    var producers: [2]std.Thread = undefined;
    var consumers: [2]std.Thread = undefined;
    for (&producers, 0..) |*t, i| t.* = try std.Thread.spawn(.{}, vrb_mpmc_producer, .{&ctxs[i]});
    for (&consumers, 0..) |*t, i| t.* = try std.Thread.spawn(.{}, vrb_mpmc_consumer, .{&ctxs[2 + i]});
    for (producers) |t| t.join();
    for (consumers) |t| t.join();

    try testing.expectEqual(total, consumed.load(.monotonic));
    try testing.expectEqual(@as(u32, 0), rb.count());
}
