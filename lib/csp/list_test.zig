const std = @import("std");
const testing = std.testing;
const list = @import("list.zig");

const Item = struct {
    node: list.List = .{},
    value: u32,
};

fn cmpItem(a: *const list.List, b: *const list.List) i32 {
    const ia: *const Item = @fieldParentPtr("node", a);
    const ib: *const Item = @fieldParentPtr("node", b);
    if (ia.value < ib.value) return -1;
    if (ia.value > ib.value) return 1;
    return 0;
}

test "list add splice sort" {
    var head: list.List = .{};
    head.init();
    defer head.final();
    var items: [5]Item = undefined;
    for (&items, 0..) |*item, i| {
        item.* = .{ .value = @intCast(5 - i) };
        item.node.init();
        head.addTail(&item.node);
    }
    try testing.expectEqual(@as(usize, 5), head.length());
    try testing.expect(!head.empty());
    head.sort(cmpItem);
    var expected: u32 = 1;
    var it = head.iterator();
    while (it.next()) |node| : (expected += 1) {
        const item: *Item = @fieldParentPtr("node", node);
        try testing.expectEqual(expected, item.value);
    }
    try testing.expectEqual(@as(u32, 6), expected);

    var other: list.List = .{};
    other.init();
    other.splice(&head);
    try testing.expect(head.empty());
    try testing.expectEqual(@as(usize, 5), other.length());
}
