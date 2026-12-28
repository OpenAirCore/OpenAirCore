const std = @import("std");
const testing = std.testing;
const obj_arc = @import("obj_arc.zig");

test "obj arc ref counting" {
    var arc = obj_arc.ObjArc.init(2);
    try testing.expectEqual(@as(i32, 2), arc.count());
    try testing.expectEqual(@as(i32, 2), arc.incCount());
    try testing.expectEqual(@as(i32, 3), arc.count());
    try testing.expectEqual(@as(i32, 3), arc.decCount());
    try testing.expectEqual(@as(i32, 2), arc.count());
}
