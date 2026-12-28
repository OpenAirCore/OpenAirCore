const std = @import("std");

const Allocator = std.mem.Allocator;

pub const Level = enum { debug, info, warn, err, butt };

pub const Log = struct {
    allocator: Allocator,
    level: Level = .debug,
    tick: u64 = 0,
    app_type: []const u8 = "",
    module_names: ?[]const []const u8 = null,
    prefix_len: usize = 0,

    pub fn init(allocator: Allocator) Log {
        return .{ .allocator = allocator };
    }

    pub fn deinit(_: *Log) void {}

    pub fn setLevel(self: *Log, level: Level) void {
        self.level = level;
    }

    pub fn setAppType(self: *Log, app_type: []const u8) void {
        self.app_type = app_type;
    }

    pub fn setModuleName(self: *Log, names: []const []const u8, prefix_len: usize) void {
        self.module_names = names;
        self.prefix_len = prefix_len;
    }

    pub fn updateTick(self: *Log, tick: u64) void {
        self.tick = tick;
    }

    pub fn print(self: *Log, module_id: u32, level: Level, comptime fmt: []const u8, args: anytype) void {
        if (@backingInt(level) < @backingInt(self.level)) return;
        var buffer: [2048]u8 = undefined;
        var fbs = std.Io.Writer.fixed(&buffer);
        const writer = &fbs;
        writer.print("[{x:0>4}][{s}][{s}:{s}] ", .{
            self.tick & 0xffff,
            @tagName(level),
            self.app_type,
            self.moduleName(module_id),
        }) catch return;
        writer.print(fmt, args) catch return;
        writer.writeByte('\n') catch {};
        std.debug.print("{s}", .{buffer[0..writer.end]});
    }

    pub fn printMem(self: *Log, module_id: u32, level: Level, data: []const u8) void {
        if (@backingInt(level) < @backingInt(self.level)) return;
        var hex_buf: [4096]u8 = undefined;
        var fbs = std.Io.Writer.fixed(&hex_buf);
        const writer = &fbs;
        writer.print("[{s}:{s}] ", .{ self.app_type, self.moduleName(module_id) }) catch return;
        for (data, 0..) |b, i| {
            writer.print("{x:0>2}", .{b}) catch return;
            writer.writeByte(if ((i + 1) % 16 == 0) '\n' else ' ') catch return;
        }
        writer.writeByte('\n') catch {};
        std.debug.print("{s}", .{hex_buf[0..writer.end]});
    }

    fn moduleName(self: *const Log, module_id: u32) []const u8 {
        const names = self.module_names orelse return "XXXXXX";
        if (module_id >= names.len) return "XXXXXX";
        const raw = names[module_id];
        if (self.prefix_len <= raw.len) return raw[self.prefix_len..];
        return raw;
    }
};
