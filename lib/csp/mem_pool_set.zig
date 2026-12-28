const std = @import("std");
const cmn = @import("misc.zig");
const mp = @import("mem_pool.zig");

const Allocator = std.mem.Allocator;

pub const Desc = struct {
    size: u32,
    count: u32,
};

pub const Alg = enum { normal, mult, power2 };
pub const Type = mp.Type;

const Entry = struct {
    size: u32,
    base_addr: usize,
    end_addr: usize,
    pool: *mp.MemPool,
};

const PaddedCounter = struct {
    value: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    _pad: [60]u8 = @splat(0),
};

const Stats = struct {
    get_count: PaddedCounter align(64) = .{},
    put_count: PaddedCounter align(64) = .{},
};

/// A managed set of memory pools grouped by size.
pub const MemPoolSet = struct {
    allocator: Allocator,
    alg: Alg,
    con_type: Type,
    entries: std.ArrayList(Entry),
    min_addr: usize = 0,
    max_addr: usize = 0,
    mem_size_base_shift: u5 = 0,
    mem_size_max: u32 = 0,
    stats: Stats align(64) = .{},

    pub fn init(allocator: Allocator, alg: Alg, con_type: Type) MemPoolSet {
        return .{
            .allocator = allocator,
            .alg = alg,
            .con_type = con_type,
            .entries = .empty,
        };
    }

    pub fn deinit(self: *MemPoolSet) void {
        for (self.entries.items) |entry| {
            entry.pool.deinit();
            self.allocator.destroy(entry.pool);
        }
        self.entries.deinit(self.allocator);
    }

    fn rebuildAddressBounds(self: *MemPoolSet) void {
        if (self.entries.items.len == 0) {
            self.min_addr = 0;
            self.max_addr = 0;
            return;
        }
        var min_addr = self.entries.items[0].base_addr;
        var max_addr = self.entries.items[0].end_addr;
        for (self.entries.items[1..]) |entry| {
            if (entry.base_addr < min_addr) min_addr = entry.base_addr;
            if (entry.end_addr > max_addr) max_addr = entry.end_addr;
        }
        self.min_addr = min_addr;
        self.max_addr = max_addr;
    }

    inline fn statsGetInc(self: *MemPoolSet) void {
        if (self.con_type == .none) {
            self.stats.get_count.value.raw +%= 1;
        } else {
            _ = self.stats.get_count.value.fetchAdd(1, .monotonic);
        }
    }

    inline fn statsPutInc(self: *MemPoolSet) void {
        if (self.con_type == .none) {
            self.stats.put_count.value.raw +%= 1;
        } else {
            _ = self.stats.put_count.value.fetchAdd(1, .monotonic);
        }
    }

    fn validateSizes(self: *MemPoolSet, extra: []const Desc) bool {
        const total = self.entries.items.len + extra.len;
        if (total == 0) return true;

        const base: u32 = if (self.entries.items.len > 0) self.entries.items[0].size else extra[0].size;
        if (!cmn.isPower2(base)) return false;

        var idx: usize = 0;
        var prev: u32 = base;
        while (idx < total) : (idx += 1) {
            const size: u32 = if (idx < self.entries.items.len)
                self.entries.items[idx].size
            else
                extra[idx - self.entries.items.len].size;
            switch (self.alg) {
                .normal => {
                    if (size < prev) return false;
                    prev = size;
                },
                .mult => {
                    const expected: u64 = @as(u64, base) * (idx + 1);
                    if (expected > std.math.maxInt(u32) or size != @as(u32, @intCast(expected))) return false;
                },
                .power2 => {
                    if (idx >= 32) return false;
                    const expected: u64 = @as(u64, base) << @intCast(idx);
                    if (expected > std.math.maxInt(u32) or size != @as(u32, @intCast(expected))) return false;
                },
            }
        }
        return true;
    }

    pub fn addMemToPool(self: *MemPoolSet, size: u32, count: u32) !void {
        const descs = [_]Desc{.{ .size = size, .count = count }};
        try self.addMemToPoolExt(&descs);
    }

    pub fn addMemToPoolExt(self: *MemPoolSet, descs: []const Desc) !void {
        if (descs.len == 0) return;
        if (!self.validateSizes(descs)) return error.InvalidPoolConfig;

        const old_len = self.entries.items.len;
        for (descs) |desc| {
            const tag: u32 = @intCast(self.entries.items.len);
            var pool = mp.MemPool.init(self.allocator, .{
                .count = desc.count,
                .size = desc.size,
                .type = self.con_type,
                .track_stats = false,
                .tag = tag,
            }) catch |err| {
                for (self.entries.items[old_len..]) |entry| {
                    entry.pool.deinit();
                    self.allocator.destroy(entry.pool);
                }
                self.entries.shrinkRetainingCapacity(old_len);
                self.rebuildAddressBounds();
                return err;
            };
            const pool_ptr = self.allocator.create(mp.MemPool) catch |err| {
                pool.deinit();
                for (self.entries.items[old_len..]) |entry| {
                    entry.pool.deinit();
                    self.allocator.destroy(entry.pool);
                }
                self.entries.shrinkRetainingCapacity(old_len);
                self.rebuildAddressBounds();
                return err;
            };
            pool_ptr.* = pool;
            const entry = Entry{
                .size = desc.size,
                .base_addr = pool_ptr.baseAddress(),
                .end_addr = pool_ptr.endAddress(),
                .pool = pool_ptr,
            };
            self.entries.append(self.allocator, entry) catch |err| {
                pool_ptr.deinit();
                self.allocator.destroy(pool_ptr);
                for (self.entries.items[old_len..]) |old_entry| {
                    old_entry.pool.deinit();
                    self.allocator.destroy(old_entry.pool);
                }
                self.entries.shrinkRetainingCapacity(old_len);
                self.rebuildAddressBounds();
                return err;
            };
            if (self.entries.items.len == 1) {
                self.min_addr = entry.base_addr;
                self.max_addr = entry.end_addr;
            } else {
                if (entry.base_addr < self.min_addr) self.min_addr = entry.base_addr;
                if (entry.end_addr > self.max_addr) self.max_addr = entry.end_addr;
            }
        }

        if (old_len == 0 and self.entries.items.len > 0) {
            self.mem_size_base_shift = 0;
            const base = self.entries.items[0].size;
            while ((@as(u64, 1) << self.mem_size_base_shift) < base) : (self.mem_size_base_shift += 1) {}
        }
        for (descs) |desc| {
            if (desc.size > self.mem_size_max) self.mem_size_max = desc.size;
        }
    }

    inline fn startIndex(self: *const MemPoolSet, size: u32) usize {
        return switch (self.alg) {
            .normal => 0,
            .mult => if (size == 0) 0 else @intCast((@as(u64, size) - 1) >> self.mem_size_base_shift),
            .power2 => blk: {
                const x = @as(u64, size) >> self.mem_size_base_shift;
                if (x <= 1) break :blk 0;
                break :blk @intCast(64 - @clz(x - 1));
            },
        };
    }

    pub fn get(self: *MemPoolSet, size: u32) ?[]u8 {
        const entries = self.entries.items;
        var i = self.startIndex(size);
        while (i < entries.len) : (i += 1) {
            const entry = entries[i];
            if (entry.size >= size) {
                if (entry.pool.get(size)) |chunk| {
                    self.statsGetInc();
                    return chunk;
                }
            }
        }
        return null;
    }

    /// On failure ownership stays with the caller. Concurrent callers must retry
    /// the same chunk: `PutFail` can be a transient condition of the free-index ring.
    pub fn put(self: *MemPoolSet, chunk: []u8) !void {
        const chunk_addr = @intFromPtr(chunk.ptr);
        const entries = self.entries.items;
        if (entries.len == 0 or chunk_addr < self.min_addr or chunk_addr > self.max_addr) return error.PutFail;
        const header_addr = chunk_addr - mp.BLOCK_HEADER_SIZE;
        if (header_addr < self.min_addr) return error.PutFail;
        const header: *mp.BlockHeader = @ptrFromInt(header_addr);
        const tag = header.tag;
        if (tag >= entries.len) return error.PutFail;
        try entries[tag].pool.put(chunk);
        self.statsPutInc();
    }

    pub fn getCount(self: *const MemPoolSet) u32 {
        if (self.con_type == .none) return self.stats.get_count.value.raw;
        return self.stats.get_count.value.load(.monotonic);
    }

    pub fn putCount(self: *const MemPoolSet) u32 {
        if (self.con_type == .none) return self.stats.put_count.value.raw;
        return self.stats.put_count.value.load(.monotonic);
    }

    pub fn resetStats(self: *MemPoolSet) void {
        if (self.con_type == .none) {
            self.stats.get_count.value.raw = 0;
            self.stats.put_count.value.raw = 0;
        } else {
            self.stats.get_count.value.store(0, .monotonic);
            self.stats.put_count.value.store(0, .monotonic);
        }
    }

    pub fn dumpStats(self: *const MemPoolSet, writer: anytype) !void {
        try writer.print("MemPoolGetCount[{d}], MemPoolPutCount[{d}]", .{ self.getCount(), self.putCount() });
    }
};
