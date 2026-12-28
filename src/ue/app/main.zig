//! UE application entry point.

const std = @import("std");
const ue = @import("ue");

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    var ue_app = try ue.Ue.init(allocator, .{});
    defer ue_app.deinit();

    try ue_app.start();
    defer ue_app.stop() catch {};

    std.debug.print("OpenAirCore UE app ready (L1/L2/L3/NAS)\n", .{});
}
