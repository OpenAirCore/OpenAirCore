//! Core Network application entry point.

const std = @import("std");
const cn = @import("cn");

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    var core = try cn.Cn.init(allocator, .{});
    defer core.deinit();

    try core.start();
    defer core.stop() catch {};

    std.debug.print("OpenAirCore CN app ready (AMF/SMF/UPF)\n", .{});
}
