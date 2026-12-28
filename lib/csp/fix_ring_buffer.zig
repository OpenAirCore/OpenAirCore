const std = @import("std");
const cmn = @import("misc.zig");

const Allocator = std.mem.Allocator;

const FRB_ALIGN_SIZE: u32 = 16;
const MEM_CHECK_FLAG: u32 = 0x1133_2244;
const ACTUAL_SIZE_MASK: u32 = 0x3fff_ffff;
const ACTUAL_SIZE_WR_BUSY: u32 = 0x8000_0000;
const ACTUAL_SIZE_RD_BUSY: u32 = 0x4000_0000;
const ACTUAL_SIZE_BUSY_MASK: u32 = ACTUAL_SIZE_WR_BUSY | ACTUAL_SIZE_RD_BUSY;

pub const Type = enum { none, spsc, spmc, mpsc, mpmc };

const ElmntHeader = struct {
    check: u32,
    seq: std.atomic.Value(u32),
    actual_size: std.atomic.Value(u32),
};

const Context = struct {
    allocator: Allocator,
    type: Type,
    buffer: []align(@alignOf(ElmntHeader)) u8,
    buffer_size: u32,
    count: std.atomic.Value(u32),
    elmnt_num: u32,
    elmnt_num_mask: u32,
    elmnt_size: u32,
    data_size: u32,
    is_mp: bool,
    is_mc: bool,
    wr_idx: std.atomic.Value(u32),
    rd_idx: std.atomic.Value(u32),
};

fn headerAt(context: *Context, index: u32) *ElmntHeader {
    const offset = @as(usize, index & context.elmnt_num_mask) * context.elmnt_size;
    return @ptrFromInt(@intFromPtr(context.buffer.ptr) + offset);
}

fn chunkPtr(header: *ElmntHeader) [*]u8 {
    return @ptrFromInt(@intFromPtr(header) + @sizeOf(ElmntHeader));
}

fn headerFromChunk(chunk: [*]u8) *ElmntHeader {
    return @ptrFromInt(@intFromPtr(chunk) - @sizeOf(ElmntHeader));
}

/// Fixed-size, lock-free ring buffer supporting zero-copy access.
pub const FixRingBuffer = struct {
    pub const Options = struct {
        type: Type = .none,
        data_num: u32 = undefined,
        data_size: u32 = undefined,
    };

    context: Context,

    pub fn init(allocator: Allocator, options: Options) !FixRingBuffer {
        if (!cmn.isPower2(options.data_num)) return error.DataNumIsNotPow2;
        if (options.data_size > ACTUAL_SIZE_MASK) return error.DataSizeTooLarge;

        const header_size: u32 = @sizeOf(ElmntHeader);
        const align_size_u32: u32 = cmn.calcAlignSize(options.data_size + header_size, FRB_ALIGN_SIZE);
        if (align_size_u32 < header_size + options.data_size) return error.DataSizeTooLarge;
        const align_size: usize = align_size_u32;

        const buffer_size: usize = std.math.mul(usize, options.data_num, align_size) catch return error.BufferSizeOverflow;
        if (buffer_size > std.math.maxInt(u32)) return error.BufferSizeOverflow;

        const buffer = try allocator.alignedAlloc(u8, std.mem.Alignment.of(ElmntHeader), buffer_size);
        errdefer allocator.free(buffer);

        var i: u32 = 0;
        while (i < options.data_num) : (i += 1) {
            const header: *ElmntHeader = @ptrFromInt(@intFromPtr(buffer.ptr) + align_size * i);
            header.check = MEM_CHECK_FLAG;
            header.seq = std.atomic.Value(u32).init(i);
            header.actual_size = std.atomic.Value(u32).init(0);
        }

        var is_mp = false;
        var is_mc = false;
        switch (options.type) {
            .none, .spsc => {},
            .spmc => is_mc = true,
            .mpsc => is_mp = true,
            .mpmc => {
                is_mp = true;
                is_mc = true;
            },
        }

        return .{ .context = .{
            .allocator = allocator,
            .type = options.type,
            .buffer = buffer,
            .buffer_size = @intCast(buffer_size),
            .count = std.atomic.Value(u32).init(0),
            .elmnt_num = options.data_num,
            .elmnt_num_mask = options.data_num - 1,
            .elmnt_size = align_size_u32,
            .data_size = options.data_size,
            .is_mp = is_mp,
            .is_mc = is_mc,
            .wr_idx = std.atomic.Value(u32).init(0),
            .rd_idx = std.atomic.Value(u32).init(0),
        } };
    }

    pub fn deinit(self: *FixRingBuffer) void {
        self.context.allocator.free(self.context.buffer);
    }

    fn chunkToHeader(self: *const FixRingBuffer, chunk: [*]u8) ?*ElmntHeader {
        const context = &self.context;
        const chunk_addr = @intFromPtr(chunk);
        const base_addr = @intFromPtr(context.buffer.ptr);
        const header_size = @sizeOf(ElmntHeader);
        if (chunk_addr < base_addr + header_size) return null;
        const rel = chunk_addr - (base_addr + header_size);
        if (rel >= context.buffer_size) return null;
        if (rel % context.elmnt_size != 0) return null;
        return @ptrFromInt(chunk_addr - header_size);
    }

    inline fn writeRequestCore(self: *FixRingBuffer, size: u32) ?[*]u8 {
        const context = &self.context;

        while (true) {
            const curr_wr_idx = context.wr_idx.load(.monotonic);
            const next_wr_idx = curr_wr_idx +% 1;
            const header = headerAt(context, curr_wr_idx);
            const expected_seq: u32 = if (context.elmnt_num == 1) (curr_wr_idx << 1) else curr_wr_idx;

            if (header.seq.load(.acquire) != expected_seq) {
                if (curr_wr_idx != context.wr_idx.load(.monotonic)) continue;
                return null;
            }

            if (context.is_mp) {
                // 这个 CAS 只负责预约槽位；payload 的发布由后续的槽位
                // sequence release store 完成。
                if (context.wr_idx.cmpxchgWeak(curr_wr_idx, next_wr_idx, .monotonic, .monotonic)) |_| continue;
            } else {
                context.wr_idx.store(next_wr_idx, .monotonic);
            }

            std.debug.assert(header.check == MEM_CHECK_FLAG);
            header.actual_size.store(size | ACTUAL_SIZE_WR_BUSY, .monotonic);
            return chunkPtr(header);
        }
    }

    pub fn writeRequest(self: *FixRingBuffer, size: u32) ?[*]u8 {
        if (size > self.context.data_size) return null;
        return self.writeRequestCore(size);
    }

    inline fn writeProduceCore(self: *FixRingBuffer, header: *ElmntHeader) void {
        const context = &self.context;
        const actual = header.actual_size.load(.monotonic);
        if ((actual & ACTUAL_SIZE_BUSY_MASK) != ACTUAL_SIZE_WR_BUSY) return;
        const size = actual & ACTUAL_SIZE_MASK;
        if (size > context.data_size) return;

        header.actual_size.store(size, .monotonic);
        if (context.type == .none) {
            context.count.raw +%= 1;
        } else {
            _ = context.count.fetchAdd(1, .monotonic);
        }
        const seq = header.seq.load(.monotonic);
        header.seq.store(seq +% 1, .release);
    }

    pub fn writeProduce(self: *FixRingBuffer, chunk: [*]u8) void {
        const header = self.chunkToHeader(chunk) orelse return;
        self.writeProduceCore(header);
    }

    inline fn readRequestCore(self: *FixRingBuffer, size: *u32) ?[*]u8 {
        const context = &self.context;
        while (true) {
            const curr_rd_idx = context.rd_idx.load(.monotonic);
            const next_rd_idx = curr_rd_idx +% 1;
            const header = headerAt(context, curr_rd_idx);
            const expected_seq: u32 = if (context.elmnt_num == 1) ((curr_rd_idx << 1) | 1) else next_rd_idx;

            if (header.seq.load(.acquire) != expected_seq) {
                if (curr_rd_idx != context.rd_idx.load(.monotonic)) continue;
                return null;
            }

            if (context.is_mc) {
                // 这个 CAS 只负责预约槽位；槽位复用由 readConsumeCore 中的
                // sequence release store 发布。
                if (context.rd_idx.cmpxchgWeak(curr_rd_idx, next_rd_idx, .monotonic, .monotonic)) |_| continue;
            } else {
                context.rd_idx.store(next_rd_idx, .monotonic);
            }

            std.debug.assert(header.check == MEM_CHECK_FLAG);
            const actual = header.actual_size.load(.monotonic) & ACTUAL_SIZE_MASK;
            size.* = actual;
            header.actual_size.store(actual | ACTUAL_SIZE_RD_BUSY, .monotonic);
            return chunkPtr(header);
        }
    }

    pub fn readRequest(self: *FixRingBuffer, size: *u32) ?[*]u8 {
        return self.readRequestCore(size);
    }

    inline fn readConsumeCore(self: *FixRingBuffer, header: *ElmntHeader) void {
        const context = &self.context;
        const actual = header.actual_size.load(.monotonic);
        if ((actual & ACTUAL_SIZE_BUSY_MASK) != ACTUAL_SIZE_RD_BUSY) return;
        header.actual_size.store(actual & ACTUAL_SIZE_MASK, .monotonic);
        if (context.type == .none) {
            context.count.raw -%= 1;
        } else {
            _ = context.count.fetchSub(1, .monotonic);
        }

        var seq = header.seq.load(.monotonic);
        seq = if (context.elmnt_num == 1) seq +% 1 else seq +% context.elmnt_num -% 1;
        header.seq.store(seq, .release);
    }

    pub fn readConsume(self: *FixRingBuffer, chunk: [*]u8) void {
        const header = self.chunkToHeader(chunk) orelse return;
        self.readConsumeCore(header);
    }

    pub fn put(self: *FixRingBuffer, data: [*]u8, size: u32) !void {
        const context = &self.context;
        if (size > context.data_size) return error.PutFail;
        const chunk = self.writeRequestCore(size) orelse return error.PutFail;
        if (size > 0) @memcpy(chunk[0..size], data[0..size]);
        self.writeProduceCore(headerFromChunk(chunk));
    }

    pub fn get(self: *FixRingBuffer, buff: [*]u8, size: u32) !void {
        var chunk_size: u32 = 0;
        const chunk = self.readRequestCore(&chunk_size) orelse return error.GetFail;
        const header = headerFromChunk(chunk);
        if (chunk_size > size) {
            self.readConsumeCore(header);
            return error.GetFail;
        }
        if (chunk_size > 0) @memcpy(buff[0..chunk_size], chunk[0..chunk_size]);
        self.readConsumeCore(header);
    }

    pub fn count(self: *FixRingBuffer) u32 {
        if (self.context.type == .none) return self.context.count.raw;
        return self.context.count.load(.monotonic);
    }

    pub fn isEmpty(self: *FixRingBuffer) bool {
        return self.count() == 0;
    }
};
