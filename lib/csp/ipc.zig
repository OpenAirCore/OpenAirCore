const std = @import("std");
const vrb = @import("var_ring_buffer.zig");

const Allocator = std.mem.Allocator;
const io = std.Options.debug_io;

pub const Type = vrb.Type;

var registry_mutex: std.Io.Mutex = .init;
var registry: ?std.StringHashMap(*IpcSvc) = null;

fn getRegistry() *std.StringHashMap(*IpcSvc) {
    if (registry == null) {
        registry = std.StringHashMap(*IpcSvc).init(std.heap.page_allocator);
    }
    return &registry.?;
}

pub const IpcSvc = struct {
    allocator: Allocator,
    name: []u8,
    rb: vrb.VarRingBuffer,

    pub fn create(allocator: Allocator, name: []const u8, buff_size: u32, con_type: Type) !*IpcSvc {
        if (name.len == 0) return error.InvalidName;
        const self = try allocator.create(IpcSvc);
        errdefer allocator.destroy(self);
        const name_dup = try allocator.dupe(u8, name);
        errdefer allocator.free(name_dup);
        var rb = try vrb.VarRingBuffer.init(allocator, .{ .type = con_type, .buff_size = buff_size });
        errdefer rb.deinit();

        self.* = .{ .allocator = allocator, .name = name_dup, .rb = rb };

        registry_mutex.lockUncancelable(io);
        defer registry_mutex.unlock(io);
        const reg = getRegistry();
        if (reg.contains(name)) return error.AlreadyExists;
        reg.put(name_dup, self) catch return error.OutOfMemory;
        return self;
    }

    pub fn destroy(self: *IpcSvc) void {
        registry_mutex.lockUncancelable(io);
        _ = getRegistry().remove(self.name);
        registry_mutex.unlock(io);
        self.rb.deinit();
        self.allocator.free(self.name);
        self.allocator.destroy(self);
    }

    pub fn readRequest(self: *IpcSvc, size: *u32) ?[*]u8 {
        return self.rb.readRequest(size);
    }

    pub fn readConsume(self: *IpcSvc, chunk: [*]u8) void {
        self.rb.readConsume(chunk);
    }

    pub fn get(self: *IpcSvc, buff: [*]u8, size: u32) !void {
        return self.rb.get(buff, size);
    }
};

pub const IpcCli = struct {
    allocator: Allocator,
    svc: *IpcSvc,

    pub fn connect(allocator: Allocator, name: []const u8, timeout_ms: u64) !*IpcCli {
        _ = timeout_ms;
        registry_mutex.lockUncancelable(io);
        defer registry_mutex.unlock(io);
        const svc = getRegistry().get(name) orelse return error.NotFound;
        const self = try allocator.create(IpcCli);
        self.* = .{ .allocator = allocator, .svc = svc };
        return self;
    }

    pub fn disconnect(self: *IpcCli) void {
        self.allocator.destroy(self);
    }

    pub fn writeRequest(self: *IpcCli, size: u32) ?[*]u8 {
        return self.svc.rb.writeRequest(size);
    }

    pub fn writeProduce(self: *IpcCli, chunk: [*]u8) void {
        self.svc.rb.writeProduce(chunk);
    }

    pub fn put(self: *IpcCli, data: [*]u8, size: u32) !void {
        try self.svc.rb.put(data, size);
    }
};
