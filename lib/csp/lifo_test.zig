const std = @import("std");
const testing = std.testing;
const lifo_mod = @import("lifo.zig");

test "lifo semantics" {
    const allocator = testing.allocator;
    const capacity: u32 = 64;
    var lifo = try lifo_mod.Lifo.init(allocator, .{ .type = .none, .capacity = capacity });
    defer lifo.deinit();

    try testing.expectEqual(capacity, lifo.count());
    var loop: u32 = 0;
    while (loop < capacity) : (loop += 1) {
        const idx = try lifo.get();
        try testing.expectEqual(loop, idx);
    }
    try testing.expectError(error.LifoIsEmpty, lifo.get());
    try testing.expectEqual(@as(u32, 0), lifo.count());

    loop = 0;
    while (loop < capacity) : (loop += 1) try lifo.put(loop);

    loop = 0;
    while (loop < capacity) : (loop += 1) {
        try testing.expectError(error.NodeAlreadyInLifo, lifo.put(loop));
    }
    try testing.expectError(error.IndexLargerThanCapacity, lifo.put(capacity));

    loop = 0;
    while (loop < capacity) : (loop += 1) {
        const idx = try lifo.get();
        try testing.expectEqual(capacity - 1 - loop, idx);
    }
    try testing.expectError(error.LifoIsEmpty, lifo.get());
}

test "lifo invalid config" {
    const allocator = testing.allocator;
    try testing.expectError(error.CapacityTooSmall, lifo_mod.Lifo.init(allocator, .{ .capacity = 0 }));
    try testing.expectError(error.CapacityTooBig, lifo_mod.Lifo.init(allocator, .{ .capacity = 0x4000_0000 }));
}
