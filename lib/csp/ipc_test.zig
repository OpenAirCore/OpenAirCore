const std = @import("std");
const testing = std.testing;
const ipc = @import("ipc.zig");

test "ipc service and client same process" {
    const allocator = testing.allocator;
    const svc = try ipc.IpcSvc.create(allocator, "csp_zig_test_ipc", 1024, .mpmc);
    defer svc.destroy();

    const cli = try ipc.IpcCli.connect(allocator, "csp_zig_test_ipc", 0);
    defer cli.disconnect();

    var payload: [32]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @intCast(i);
    try cli.put(&payload, payload.len);
    var out: [64]u8 = undefined;
    try svc.get(&out, out.len);
    try testing.expectEqual(@as(u32, 32), 32);
    try testing.expectEqualSlices(u8, &payload, out[0..payload.len]);

    try cli.put(&payload, payload.len);
    var sz: u32 = 0;
    const chunk = svc.readRequest(&sz).?;
    try testing.expectEqual(@as(u32, 32), sz);
    try testing.expectEqualSlices(u8, &payload, chunk[0..sz]);
    svc.readConsume(chunk);
}
