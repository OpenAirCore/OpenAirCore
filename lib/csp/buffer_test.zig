const std = @import("std");
const testing = std.testing;
const buffer = @import("buffer.zig");

test "buffer lifecycle and growth" {
    const allocator = testing.allocator;
    var buf = try buffer.Buffer.init(allocator, 8);
    defer buf.deinit();

    try testing.expectEqual(@as(usize, 8), buf.headSize());
    @memset(buf.headPtr(), 0x11);
    const body = try buf.addBodyExt("hello");
    try testing.expectEqualStrings("hello", body);
    try testing.expectEqual(@as(usize, 5), buf.bodySize());
    try testing.expect(buf.storage.ptr == buf.headPtr().ptr);

    const tail = try buf.addBodyExt(" world");
    try testing.expectEqualStrings(" world", tail);
    try testing.expectEqual(@as(usize, 11), buf.bodySize());

    buf.reset();
    try testing.expectEqual(@as(usize, 0), buf.bodySize());
    try testing.expectEqual(@as(u8, 0x11), buf.headPtr()[0]);

    const cut_data = try buf.addBodyExt("abcdef");
    try testing.expectEqualStrings("abcdef", cut_data);
    const cut = buf.cutBody(3).?;
    try testing.expectEqualStrings("def", cut);
    try testing.expectEqual(@as(usize, 3), buf.bodySize());

    const big = try buf.addBody(9000);
    try testing.expectEqual(@as(usize, 9003), buf.bodySize());
    try testing.expect(big.len == 9000);
}

test "buffer ext" {
    const allocator = testing.allocator;
    var ext: [64]u8 = undefined;
    var buf = try buffer.Buffer.initExt(allocator, 0, &ext);
    defer buf.deinit();
    try testing.expect(buf.isExt());
    try testing.expectEqual(@as(usize, 64), buf.capacity());
    const body = try buf.addBodyExt("abc");
    try testing.expectEqualStrings("abc", body);
    _ = try buf.addBody(100);
    try testing.expect(!buf.isExt());
    try testing.expect(buf.bodySize() == 103);
}
