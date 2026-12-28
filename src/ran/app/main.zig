//! RAN application entry point.

const std = @import("std");
const ran = @import("ran");

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    var ran_app = try ran.Ran.init(allocator, .{});
    defer ran_app.deinit();

    try ran_app.start();
    defer ran_app.stop() catch {};

    std.debug.print("OpenAirCore RAN app ready (L1/L2/L3)\n", .{});
}
