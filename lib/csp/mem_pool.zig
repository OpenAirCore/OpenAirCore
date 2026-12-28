const std = @import("std");
const cmn = @import("misc.zig");
const fix = @import("fix_ring_buffer.zig");

const Allocator = std.mem.Allocator;

pub const Type = fix.Type;

pub const BlockHeader = extern struct {
    index: u32,
    req_size: u32,
    in_use: u32,
    tag: u32,
};

pub const BLOCK_HEADER_SIZE: u32 = @sizeOf(BlockHeader);

/// Fixed-size concurrent memory pool.
pub const MemPool = struct {
    pub const Options = struct {
        count: u32 = undefined,
        size: u32 = undefined,
        type: Type = .none,
        track_stats: bool = true,
        tag: u32 = 0,
    };

    allocator: Allocator,
    type: Type,
    chunk_size: u32,
    align_size: u32,
    capacity: u32,
    track_stats: bool,
    buffer: []align(@alignOf(u64)) u8,
    free_ring: fix.FixRingBuffer,
    stats_alloc_count: std.atomic.Value(u32),
    stats_free_count: std.atomic.Value(u32),

    pub fn init(allocator: Allocator, options: Options) !MemPool {
        if (!cmn.isPower2(options.count)) return error.CountIsNotPow2;
        if (options.size > 0x3fff_ffff) return error.SizeTooLarge;

        const align_size_u64 = cmn.calcAlignSize64(@as(u64, options.size) + BLOCK_HEADER_SIZE, 8);
        if (align_size_u64 > std.math.maxInt(u32)) return error.SizeTooLarge;
        const align_size: u32 = @intCast(align_size_u64);

        const total_u64 = std.math.mul(u64, options.count, align_size) catch return error.BufferSizeOverflow;
        if (total_u64 > std.math.maxInt(usize)) return error.BufferSizeOverflow;
        const total: usize = @intCast(total_u64);

        const buffer = try allocator.alignedAlloc(u8, std.mem.Alignment.of(u64), total);
        errdefer allocator.free(buffer);

        var ring = try fix.FixRingBuffer.init(allocator, .{
            .type = options.type,
            .data_num = options.count,
            .data_size = @sizeOf(u32),
        });
        errdefer ring.deinit();

        const base = @intFromPtr(buffer.ptr);
        var i: u32 = 0;
        while (i < options.count) : (i += 1) {
            const header: *BlockHeader = @ptrFromInt(base + @as(usize, i) * align_size);
            header.* = .{ .index = i, .req_size = 0, .in_use = 0, .tag = options.tag };
            var index: u32 = i;
            try ring.put(@ptrCast(&index), @sizeOf(u32));
        }

        return .{
            .allocator = allocator,
            .type = options.type,
            .chunk_size = options.size,
            .align_size = align_size,
            .capacity = options.count,
            .track_stats = options.track_stats,
            .buffer = buffer,
            .free_ring = ring,
            .stats_alloc_count = std.atomic.Value(u32).init(0),
            .stats_free_count = std.atomic.Value(u32).init(0),
        };
    }

    pub fn deinit(self: *MemPool) void {
        self.free_ring.deinit();
        self.allocator.free(self.buffer);
    }

    inline fn blockAt(self: *const MemPool, index: u32) *BlockHeader {
        return @ptrFromInt(@intFromPtr(self.buffer.ptr) + @as(usize, index) * self.align_size);
    }

    inline fn loadInUse(header: *const BlockHeader) u32 {
        return @atomicLoad(u32, &header.in_use, .acquire);
    }

    inline fn storeInUse(header: *BlockHeader, value: u32) void {
        @atomicStore(u32, &header.in_use, value, .monotonic);
    }

    inline fn statsAllocInc(self: *MemPool) void {
        if (!self.track_stats) return;
        if (self.type == .none) {
            self.stats_alloc_count.raw +%= 1;
        } else {
            _ = self.stats_alloc_count.fetchAdd(1, .monotonic);
        }
    }

    inline fn statsFreeInc(self: *MemPool) void {
        if (!self.track_stats) return;
        if (self.type == .none) {
            self.stats_free_count.raw +%= 1;
        } else {
            _ = self.stats_free_count.fetchAdd(1, .monotonic);
        }
    }

    /// Returns `null` when no block is currently available or while a concurrent
    /// operation is transiently in progress; callers should retry on `null`.
    pub fn get(self: *MemPool, size: u32) ?[]u8 {
        if (size > self.chunk_size) return null;
        var index: u32 = 0;
        self.free_ring.get(@ptrCast(&index), @sizeOf(u32)) catch return null;
        if (index >= self.capacity) return null;
        const header = self.blockAt(index);
        if (header.index != index) return null;
        if (loadInUse(header) != 0) return null;
        storeInUse(header, 1);
        header.req_size = size;
        self.statsAllocInc();
        const chunk_ptr: [*]u8 = @ptrFromInt(@intFromPtr(header) + BLOCK_HEADER_SIZE);
        return chunk_ptr[0..size];
    }

    /// Returns `error.PutFail` if `chunk` is not a valid owned block. Under
    /// concurrent access it may also fail transiently when the free-index ring
    /// cannot publish right now; ownership remains with the caller, so retry
    /// with the same chunk.
    pub fn put(self: *MemPool, chunk: []u8) !void {
        const chunk_addr = @intFromPtr(chunk.ptr);
        const base_addr = @intFromPtr(self.buffer.ptr);
        if (chunk_addr < base_addr + BLOCK_HEADER_SIZE or chunk_addr > base_addr + self.buffer.len) return error.PutFail;
        const header_addr = chunk_addr - BLOCK_HEADER_SIZE;
        const header: *BlockHeader = @ptrFromInt(header_addr);
        const index = header.index;
        if (index >= self.capacity) return error.PutFail;
        if (header_addr != base_addr + @as(usize, index) * self.align_size) return error.PutFail;
        if (loadInUse(header) != 1) return error.PutFail;

        // Clear ownership before publishing the index into the free ring.
        // Otherwise a concurrent get() could pop the index, set in_use = 1,
        // and then be overwritten by this thread's stale in_use = 0 store.
        storeInUse(header, 0);
        var idx = index;
        self.free_ring.put(@ptrCast(&idx), @sizeOf(u32)) catch {
            storeInUse(header, 1);
            return error.PutFail;
        };
        self.statsFreeInc();
    }

    pub fn owns(self: *MemPool, chunk: []u8) bool {
        const chunk_addr = @intFromPtr(chunk.ptr);
        const base_addr = @intFromPtr(self.buffer.ptr);
        return chunk_addr >= base_addr and chunk_addr < base_addr + self.buffer.len;
    }

    pub fn baseAddress(self: *const MemPool) usize {
        return @intFromPtr(self.buffer.ptr);
    }

    pub fn endAddress(self: *const MemPool) usize {
        return @intFromPtr(self.buffer.ptr) + self.buffer.len;
    }

    pub fn count(self: *MemPool) u32 {
        return self.free_ring.count();
    }

    pub fn chunkSize(self: *MemPool, chunk: []u8) u32 {
        _ = chunk;
        return self.chunk_size;
    }

    pub fn reqSize(self: *MemPool, chunk: []u8) u32 {
        const chunk_addr = @intFromPtr(chunk.ptr);
        const base_addr = @intFromPtr(self.buffer.ptr);
        if (chunk_addr < base_addr + BLOCK_HEADER_SIZE or chunk_addr >= base_addr + self.buffer.len) return 0;
        const header_addr = chunk_addr - BLOCK_HEADER_SIZE;
        const header: *BlockHeader = @ptrFromInt(header_addr);
        const index = header.index;
        if (index >= self.capacity) return 0;
        if (header_addr != base_addr + @as(usize, index) * self.align_size) return 0;
        return header.req_size;
    }

    pub fn allocCount(self: *const MemPool) u32 {
        if (!self.track_stats) return 0;
        if (self.type == .none) return self.stats_alloc_count.raw;
        return self.stats_alloc_count.load(.monotonic);
    }

    pub fn freeCount(self: *const MemPool) u32 {
        if (!self.track_stats) return 0;
        if (self.type == .none) return self.stats_free_count.raw;
        return self.stats_free_count.load(.monotonic);
    }
};
