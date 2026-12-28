const std = @import("std");
const testing = std.testing;
const notify = @import("notify.zig");

test "notify queue semantics" {
    const allocator = testing.allocator;
    var n = try notify.Notify.init(allocator);
    defer n.deinit();
    try testing.expect(!n.pollRecv(0));
    try testing.expect(n.pollSend(0));

    const msg = notify.NotifyMsg{ .id = 7, .sn = 8, .data = 0x1234 };
    try n.send(msg);
    try testing.expect(n.pollRecv(0));
    var recv: notify.NotifyMsg = .{};
    try testing.expect(n.recv(&recv));
    try testing.expectEqual(@as(u32, 7), recv.id);
    try testing.expectEqual(@as(u32, 8), recv.sn);
    try testing.expectEqual(@as(usize, 0x1234), recv.data);
    try testing.expect(!n.recv(&recv));

    try n.send(msg);
    n.clear();
    try testing.expect(!n.pollRecv(0));

    var n2 = try notify.Notify.initExt(allocator, "test_pipe_name");
    defer n2.deinit();
    try testing.expect(n2.pipe_name != null);
}
