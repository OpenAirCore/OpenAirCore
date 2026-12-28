const testing = std.testing;
const std = @import("std");
const log_mod = @import("log.zig");

test "log state and filtering" {
    const allocator = testing.allocator;
    var log = log_mod.Log.init(allocator);
    defer log.deinit();
    log.setLevel(.butt);
    log.setAppType("UT");
    const modules = [_][]const u8{ "CSP_MD_CMN", "CSP_MD_PAL" };
    log.setModuleName(&modules, 3);
    log.updateTick(0x12345);
    log.print(1, .info, "filtered", .{});
    log.print(1, .warn, "value={d}", .{42});
    log.printMem(0, .err, "abc");
    try testing.expectEqual(@as(u64, 0x12345), log.tick);
}
