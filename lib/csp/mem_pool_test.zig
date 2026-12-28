const std = @import("std");
const testing = std.testing;
const mem_pool = @import("mem_pool.zig");
const mem_pool_set = @import("mem_pool_set.zig");

test "mem pool get put metadata" {
    const allocator = testing.allocator;
    try testing.expectError(error.CountIsNotPow2, mem_pool.MemPool.init(allocator, .{ .count = 3, .size = 16 }));

    var pool = try mem_pool.MemPool.init(allocator, .{ .count = 4, .size = 32, .type = .mpmc });
    defer pool.deinit();
    try testing.expectEqual(@as(u32, 4), pool.count());
    try testing.expect(pool.get(33) == null);
    const chunk = pool.get(20).?;
    try testing.expectEqual(@as(u32, 3), pool.count());
    try testing.expectEqual(@as(u32, 32), pool.chunkSize(chunk));
    try testing.expectEqual(@as(u32, 20), pool.reqSize(chunk));
    try pool.put(chunk);
    try testing.expectEqual(@as(u32, 4), pool.count());
    try testing.expectError(error.PutFail, pool.put(chunk));
    try testing.expectEqual(@as(u32, 1), pool.freeCount());
}

test "mem pool set algorithms and stats" {
    const allocator = testing.allocator;
    var set = mem_pool_set.MemPoolSet.init(allocator, .power2, .none);
    defer set.deinit();
    try testing.expectError(error.InvalidPoolConfig, set.addMemToPool(10, 2));
    try set.addMemToPool(8, 2);
    try testing.expectError(error.InvalidPoolConfig, set.addMemToPool(13, 2));
    try set.addMemToPool(16, 2);

    const c1 = set.get(8).?;
    try testing.expectEqual(@as(u32, 1), set.getCount());
    try set.put(c1);
    try testing.expectEqual(@as(u32, 1), set.putCount());
    const c2 = set.get(9).?;
    try testing.expectEqual(@as(usize, 9), c2.len);
    try set.put(c2);
    try testing.expect(set.get(64) == null);

    var descs = [_]mem_pool_set.Desc{ .{ .size = 32, .count = 1 }, .{ .size = 64, .count = 1 } };
    try set.addMemToPoolExt(&descs);
    const c3 = set.get(40).?;
    try set.put(c3);
}

fn mpsWorker(set: *mem_pool_set.MemPoolSet, seed_in: u32, iterations: u32) void {
    var seed = seed_in;
    var done: u32 = 0;
    while (done < iterations) {
        seed = seed *% 1664525 +% 1013904223;
        const size: u32 = switch (seed % 3) {
            0 => 8,
            1 => 13,
            else => 24,
        };
        const chunk = set.get(size) orelse {
            std.Thread.yield() catch {};
            continue;
        };
        if (chunk.len != size) @panic("mem pool set returned unexpected chunk size");
        const fill: u8 = @truncate(seed);
        @memset(chunk, fill);
        for (chunk) |b| {
            if (b != fill) @panic("mem pool chunk corrupted while owned");
        }
        while (true) {
            set.put(chunk) catch {
                std.Thread.yield() catch {};
                continue;
            };
            break;
        }
        done += 1;
    }
}

test "mem pool set concurrent mpmc get put" {
    const allocator = testing.allocator;
    var set = mem_pool_set.MemPoolSet.init(allocator, .power2, .mpmc);
    defer set.deinit();
    try set.addMemToPool(8, 32);
    try set.addMemToPool(16, 32);
    try set.addMemToPool(32, 32);

    const iterations: u32 = 2000;
    var threads: [4]std.Thread = undefined;
    for (&threads, 0..) |*t, i| {
        t.* = try std.Thread.spawn(.{}, mpsWorker, .{ &set, @as(u32, @intCast(i + 1)) * 7919, iterations });
    }
    for (threads) |t| t.join();

    try testing.expectEqual(iterations * threads.len, set.getCount());
    try testing.expectEqual(iterations * threads.len, set.putCount());

    // All blocks must have been returned to the free lists.
    var free_blocks: u32 = 0;
    while (set.get(32) != null) free_blocks += 1;
    while (set.get(16) != null) free_blocks += 1;
    while (set.get(8) != null) free_blocks += 1;
    try testing.expectEqual(@as(u32, 32 * 3), free_blocks);
}
