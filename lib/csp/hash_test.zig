const std = @import("std");
const testing = std.testing;
const hash = @import("hash.zig");
const hash_table = @import("hash_table.zig");

test "hash helpers and table" {
    try testing.expectEqual(@as(u32, 42), hash.hashUint32(42));
    try testing.expect(hash.equalUint32(1, 1));
    try testing.expect(!hash.equalUint32(1, 2));
    try testing.expectEqual(hash.hashString("abc"), hash.hashString("abc"));
    try testing.expect(hash.equalString("abc", "abc"));
    try testing.expect(!hash.equalString("abc", "abd"));

    const allocator = testing.allocator;
    const Table = hash_table.HashTable(u32, u32);
    var table = try Table.init(allocator, 8);
    defer table.deinit();
    try table.insert(1, 10);
    try table.insert(2, 20);
    try table.insert(1, 11);
    try testing.expectEqual(@as(u32, 2), table.count());
    try testing.expectEqual(@as(u32, 11), table.lookup(1).?.*);
    const removed = table.remove(1).?;
    try testing.expectEqual(@as(u32, 1), removed.key);
    try testing.expectEqual(@as(u32, 11), removed.val);
    try testing.expect(table.lookup(1) == null);
    try table.resize(16);
    try testing.expectEqual(@as(u32, 20), table.lookup(2).?.*);
    try testing.expect(table.capacity() >= 16);
}
