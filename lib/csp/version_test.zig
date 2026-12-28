const std = @import("std");
const testing = std.testing;
const version = @import("version.zig");

test "version" {
    try testing.expect(version.csp_version.major == 1);
    try testing.expectEqualStrings("1.0.0", version.csp_version_str);
}
