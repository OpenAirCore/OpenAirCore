const std = @import("std");

const Allocator = std.mem.Allocator;
const io = std.Options.debug_io;

pub const NotifyMsg = struct {
    id: u32 = 0,
    sn: u32 = 0,
    data: usize = 0,
};

pub const Notify = struct {
    allocator: Allocator,
    mutex: std.Io.Mutex = .init,
    cond: std.Io.Condition = .init,
    queue: std.ArrayList(NotifyMsg) = .empty,
    capacity: usize = 4096,
    pipe_name: ?[]u8 = null,

    pub fn init(allocator: Allocator) !Notify {
        return .{ .allocator = allocator };
    }

    pub fn initExt(allocator: Allocator, pipe_name: ?[]const u8) !Notify {
        var n = Notify{ .allocator = allocator };
        if (pipe_name) |name| {
            if (name.len == 0) return error.InvalidPipeName;
            n.pipe_name = try allocator.dupe(u8, name);
        }
        return n;
    }

    pub fn deinit(self: *Notify) void {
        self.queue.deinit(self.allocator);
        if (self.pipe_name) |name| self.allocator.free(name);
        self.pipe_name = null;
    }

    pub fn send(self: *Notify, msg: NotifyMsg) !void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        if (self.queue.items.len >= self.capacity) return error.QueueFull;
        try self.queue.append(self.allocator, msg);
        self.cond.signal(io);
    }

    pub fn recv(self: *Notify, msg: *NotifyMsg) bool {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        if (self.queue.items.len == 0) return false;
        msg.* = self.queue.orderedRemove(0);
        return true;
    }

    pub fn pollSend(self: *Notify, timeout_ms: i64) bool {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        if (self.queue.items.len < self.capacity) return true;
        if (timeout_ms <= 0) return false;
        const timeout = std.Io.Timeout{ .duration = .{
            .raw = std.Io.Duration.fromMilliseconds(timeout_ms),
            .clock = .awake,
        } };
        var done = false;
        while (!done and self.queue.items.len >= self.capacity) {
            self.cond.waitTimeout(io, &self.mutex, timeout) catch |err| {
                if (err == error.Timeout) return false;
                return false;
            };
            done = self.queue.items.len < self.capacity;
        }
        return self.queue.items.len < self.capacity;
    }

    pub fn pollRecv(self: *Notify, timeout_ms: i64) bool {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        if (self.queue.items.len > 0) return true;
        if (timeout_ms <= 0) return false;
        const timeout = std.Io.Timeout{ .duration = .{
            .raw = std.Io.Duration.fromMilliseconds(timeout_ms),
            .clock = .awake,
        } };
        while (self.queue.items.len == 0) {
            self.cond.waitTimeout(io, &self.mutex, timeout) catch |err| {
                if (err == error.Timeout) return false;
                return false;
            };
            if (self.queue.items.len > 0) return true;
        }
        return true;
    }

    pub fn clear(self: *Notify) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        self.queue.clearRetainingCapacity();
    }
};
