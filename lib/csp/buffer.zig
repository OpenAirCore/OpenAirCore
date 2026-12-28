const std = @import("std");

const Allocator = std.mem.Allocator;

pub const Buffer = struct {
    pub const init_size: usize = 4096;

    allocator: Allocator,
    storage: []u8,
    head_size: usize,
    body_size: usize,
    owned: bool,

    pub fn init(allocator: Allocator, head_size: usize) !Buffer {
        if (head_size < init_size) {
            const storage = try allocator.alloc(u8, init_size);
            return .{
                .allocator = allocator,
                .storage = storage,
                .head_size = head_size,
                .body_size = 0,
                .owned = true,
            };
        }
        const cap = std.math.add(usize, head_size, init_size) catch return error.CapacityOverflow;
        const storage = try allocator.alloc(u8, cap);
        return .{
            .allocator = allocator,
            .storage = storage,
            .head_size = head_size,
            .body_size = 0,
            .owned = true,
        };
    }

    pub fn initExt(allocator: Allocator, head_size: usize, ext: []u8) !Buffer {
        if (ext.len > 0 and head_size < ext.len) {
            return .{
                .allocator = allocator,
                .storage = ext,
                .head_size = head_size,
                .body_size = 0,
                .owned = false,
            };
        }
        return init(allocator, head_size);
    }

    pub fn deinit(self: *Buffer) void {
        if (self.owned) self.allocator.free(self.storage);
        self.storage = &.{};
        self.owned = false;
        self.head_size = 0;
        self.body_size = 0;
    }

    pub fn reset(self: *Buffer) void {
        self.body_size = 0;
    }

    pub fn isExt(self: *const Buffer) bool {
        return !self.owned;
    }

    pub fn capacity(self: *const Buffer) usize {
        return self.storage.len;
    }

    pub fn headPtr(self: *Buffer) []u8 {
        return self.storage[0..self.head_size];
    }

    pub fn bodyPtr(self: *Buffer) []u8 {
        return self.storage[self.head_size .. self.head_size + self.body_size];
    }

    pub fn bodySize(self: *const Buffer) usize {
        return self.body_size;
    }

    pub fn headSize(self: *const Buffer) usize {
        return self.head_size;
    }

    pub fn freeSize(self: *const Buffer) usize {
        return self.storage.len - self.head_size - self.body_size;
    }

    pub fn enlarge(self: *Buffer, add_size: usize) !void {
        if (add_size <= self.freeSize()) return;
        const diff = add_size - self.freeSize();
        const adjust = ((diff + init_size - 1) / init_size) * init_size;
        const new_capacity = std.math.add(usize, self.storage.len, adjust) catch return error.CapacityOverflow;
        const new_storage = try self.allocator.alloc(u8, new_capacity);
        errdefer self.allocator.free(new_storage);

        const used = self.head_size + self.body_size;
        @memcpy(new_storage[0..used], self.storage[0..used]);
        if (self.owned) self.allocator.free(self.storage);
        self.storage = new_storage;
        self.owned = true;
    }

    pub fn addBody(self: *Buffer, size: usize) ![]u8 {
        if (size > self.freeSize()) try self.enlarge(size);
        const start = self.head_size + self.body_size;
        self.body_size += size;
        return self.storage[start .. start + size];
    }

    pub fn addBodyExt(self: *Buffer, data: []const u8) ![]u8 {
        const out = try self.addBody(data.len);
        @memcpy(out, data);
        return out;
    }

    pub fn cutBody(self: *Buffer, size: usize) ?[]u8 {
        if (size > self.body_size) return null;
        self.body_size -= size;
        const start = self.head_size + self.body_size;
        return self.storage[start .. start + size];
    }
};
