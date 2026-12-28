const std = @import("std");
const cmn = @import("misc.zig");

const Allocator = std.mem.Allocator;

const VRB_ALIGN_SIZE: u32 = 64;
const MEM_CHECK_FLAG: u32 = 0x1133_2244;

pub const Type = enum { none, spsc, spmc, mpsc, mpmc };

const ElmntHeader = extern struct {
    check: u32,
    req_size: u32,
    total_size: u32,
    roll_flag: u32,
};

const ProducerState = struct {
    wr_idx: std.atomic.Value(u32),
    produced_count: std.atomic.Value(u32),
};

const ConsumerState = struct {
    rd_req_idx: std.atomic.Value(u32),
    rd_cns_idx: std.atomic.Value(u32),
    consumed_count: std.atomic.Value(u32),
};

const Context = struct {
    allocator: Allocator,
    type: Type,
    buffer: []align(@alignOf(ElmntHeader)) u8,
    buffer_size: u32,
    buffer_size_mask: u32,
    rw_flag: []std.atomic.Value(u32),
    is_mp: bool,
    is_mc: bool,
    producer: ProducerState align(64),
    consumer: ConsumerState align(64),
};

fn headerAt(context: *Context, offset: u32) *ElmntHeader {
    return @ptrFromInt(@intFromPtr(context.buffer.ptr) + offset);
}

fn chunkPtr(header: *ElmntHeader) [*]u8 {
    return @ptrFromInt(@intFromPtr(header) + @sizeOf(ElmntHeader));
}

fn headerFromChunk(chunk: [*]u8) *ElmntHeader {
    return @ptrFromInt(@intFromPtr(chunk) - @sizeOf(ElmntHeader));
}

fn tailCheckPtr(header: *ElmntHeader) *align(1) u32 {
    return @ptrFromInt(@intFromPtr(header) + @sizeOf(ElmntHeader) + header.req_size);
}

// Consumers read total_size before winning the rd_req_idx/rd_cns_idx CAS, so a
// stale loser can overlap with producer reuse of the same block. Keep these
// accesses atomic even though publication is ordered by the block flag release.
inline fn loadTotalSize(header: *const ElmntHeader) u32 {
    return @atomicLoad(u32, &header.total_size, .monotonic);
}

inline fn storeTotalSize(header: *ElmntHeader, value: u32) void {
    @atomicStore(u32, &header.total_size, value, .monotonic);
}

inline fn countInc(context: *Context) void {
    if (context.type == .none) {
        context.producer.produced_count.raw +%= 1;
    } else if (context.is_mp) {
        _ = context.producer.produced_count.fetchAdd(1, .monotonic);
    } else {
        const next = context.producer.produced_count.load(.monotonic) +% 1;
        context.producer.produced_count.store(next, .monotonic);
    }
}

inline fn countDec(context: *Context) void {
    if (context.type == .none) {
        context.consumer.consumed_count.raw +%= 1;
    } else if (context.is_mc) {
        _ = context.consumer.consumed_count.fetchAdd(1, .monotonic);
    } else {
        const next = context.consumer.consumed_count.load(.monotonic) +% 1;
        context.consumer.consumed_count.store(next, .monotonic);
    }
}

/// Variable-size, lock-free ring buffer with zero-copy access.
pub const VarRingBuffer = struct {
    pub const Options = struct {
        type: Type = .none,
        buff_size: u32 = undefined,
    };

    context: Context,

    pub fn init(allocator: Allocator, options: Options) !VarRingBuffer {
        var pow2_size: u64 = 1;
        while (pow2_size < options.buff_size) : (pow2_size <<= 1) {}
        while (pow2_size < VRB_ALIGN_SIZE) : (pow2_size <<= 1) {}
        if (pow2_size > (@as(u64, 1) << 31)) return error.BufferSizeTooBig;

        const data_size: u32 = @intCast(pow2_size);
        const flag_count: usize = data_size / VRB_ALIGN_SIZE;

        const rw_flag = try allocator.alloc(std.atomic.Value(u32), flag_count);
        errdefer allocator.free(rw_flag);
        for (rw_flag, 0..) |*flag, i| {
            flag.* = std.atomic.Value(u32).init(@intCast(i));
        }

        const buffer = try allocator.alignedAlloc(u8, std.mem.Alignment.of(ElmntHeader), data_size);
        errdefer allocator.free(buffer);

        const is_mp = options.type == .mpsc or options.type == .mpmc;
        const is_mc = options.type == .spmc or options.type == .mpmc;

        return .{ .context = .{
            .allocator = allocator,
            .type = options.type,
            .buffer = buffer,
            .buffer_size = data_size,
            .buffer_size_mask = data_size - 1,
            .rw_flag = rw_flag,
            .is_mp = is_mp,
            .is_mc = is_mc,
            .producer = .{
                .wr_idx = std.atomic.Value(u32).init(0),
                .produced_count = std.atomic.Value(u32).init(0),
            },
            .consumer = .{
                .rd_req_idx = std.atomic.Value(u32).init(0),
                .rd_cns_idx = std.atomic.Value(u32).init(0),
                .consumed_count = std.atomic.Value(u32).init(0),
            },
        } };
    }

    pub fn deinit(self: *VarRingBuffer) void {
        self.context.allocator.free(self.context.buffer);
        self.context.allocator.free(self.context.rw_flag);
    }

    fn checkedChunkOffset(self: *const VarRingBuffer, chunk: [*]u8) ?u32 {
        const context = &self.context;
        const data_addr = @intFromPtr(context.buffer.ptr);
        const chunk_addr = @intFromPtr(chunk);
        const header_size = @sizeOf(ElmntHeader);
        if (chunk_addr < data_addr + header_size) return null;
        const offset64 = chunk_addr - header_size - data_addr;
        if (offset64 >= context.buffer_size or (offset64 % VRB_ALIGN_SIZE) != 0) return null;
        return @intCast(offset64);
    }

    inline fn writeRequestCore(self: *VarRingBuffer, size: u32) ?[*]u8 {
        const context = &self.context;
        const adjust_size64: u64 = @as(u64, size) + @sizeOf(ElmntHeader) + @sizeOf(u32);
        if (adjust_size64 > std.math.maxInt(u32) - (VRB_ALIGN_SIZE - 1)) return null;
        const adjust_size: u32 = @intCast(cmn.calcAlignSize64(adjust_size64, VRB_ALIGN_SIZE));

        while (true) {
            const curr_wr_idx = context.producer.wr_idx.load(.monotonic);
            const curr_wr_offset = curr_wr_idx & context.buffer_size_mask;
            const curr_rd_cns_idx = context.consumer.rd_cns_idx.load(.acquire);
            const buff_free_size = context.buffer_size -% curr_wr_idx +% curr_rd_cns_idx;

            if (adjust_size > buff_free_size) {
                if (curr_wr_idx != context.producer.wr_idx.load(.monotonic) or
                    curr_rd_cns_idx != context.consumer.rd_cns_idx.load(.acquire)) continue;
                return null;
            }

            const tail_size = context.buffer_size - curr_wr_offset;
            var roll_flag: u32 = 0;
            var total_size: u32 = 0;
            if (tail_size < adjust_size) {
                if (@as(u64, tail_size) + adjust_size > buff_free_size) {
                    if (curr_wr_idx != context.producer.wr_idx.load(.monotonic) or
                        curr_rd_cns_idx != context.consumer.rd_cns_idx.load(.acquire)) continue;
                    return null;
                }
                roll_flag = 1;
                total_size = tail_size;
            } else {
                total_size = adjust_size;
            }

            if (context.is_mp) {
                // 这个 CAS 只负责预约空间；记录通过后续的 rw_flag release
                // store 发布。
                if (context.producer.wr_idx.cmpxchgWeak(curr_wr_idx, curr_wr_idx +% total_size, .monotonic, .monotonic)) |_| continue;
            } else {
                context.producer.wr_idx.store(curr_wr_idx +% total_size, .monotonic);
            }

            const header = headerAt(context, curr_wr_offset);
            header.check = MEM_CHECK_FLAG;
            header.req_size = size;
            storeTotalSize(header, total_size);
            header.roll_flag = roll_flag;

            const flag_slot = &context.rw_flag[curr_wr_offset / VRB_ALIGN_SIZE];
            flag_slot.store(curr_wr_idx, .monotonic);

            if (roll_flag != 0) {
                flag_slot.store(curr_wr_idx +% 1, .release);
                continue;
            }

            tailCheckPtr(header).* = MEM_CHECK_FLAG;
            return chunkPtr(header);
        }
    }

    pub fn writeRequest(self: *VarRingBuffer, size: u32) ?[*]u8 {
        if (size > self.context.buffer_size) return null;
        return self.writeRequestCore(size);
    }

    inline fn writeProduceCore(self: *VarRingBuffer, offset: u32, validate: bool) void {
        const context = &self.context;
        const flag_slot = &context.rw_flag[offset / VRB_ALIGN_SIZE];
        const flag = flag_slot.load(.monotonic);
        if (validate and (flag & context.buffer_size_mask) != offset) return;

        const header = headerAt(context, offset);
        if (validate) {
            if (header.check != MEM_CHECK_FLAG) return;
            if (@as(u64, offset) + @sizeOf(ElmntHeader) + header.req_size + @sizeOf(u32) > context.buffer_size) return;
            if (tailCheckPtr(header).* != MEM_CHECK_FLAG) return;
        } else {
            std.debug.assert(header.check == MEM_CHECK_FLAG);
            std.debug.assert(tailCheckPtr(header).* == MEM_CHECK_FLAG);
        }

        countInc(context);
        flag_slot.store(flag +% 1, .release);
    }

    pub fn writeProduce(self: *VarRingBuffer, chunk: [*]u8) void {
        const offset = self.checkedChunkOffset(chunk) orelse return;
        self.writeProduceCore(offset, true);
    }

    fn updateReadConsIndex(self: *VarRingBuffer) void {
        const context = &self.context;
        while (true) {
            const curr_rd_cns_idx = context.consumer.rd_cns_idx.load(.acquire);
            const offset = curr_rd_cns_idx & context.buffer_size_mask;
            const flag_slot = &context.rw_flag[offset / VRB_ALIGN_SIZE];
            if (curr_rd_cns_idx +% 2 != flag_slot.load(.acquire)) return;

            const header = headerAt(context, offset);
            const total_size = loadTotalSize(header);

            if (context.is_mc) {
                if (context.consumer.rd_cns_idx.cmpxchgWeak(curr_rd_cns_idx, curr_rd_cns_idx +% total_size, .release, .monotonic)) |_| continue;
            } else {
                context.consumer.rd_cns_idx.store(curr_rd_cns_idx +% total_size, .release);
            }
        }
    }

    inline fn readRequestCore(self: *VarRingBuffer, size: *u32) ?[*]u8 {
        const context = &self.context;
        while (true) {
            const curr_rd_req_idx = context.consumer.rd_req_idx.load(.monotonic);
            const offset = curr_rd_req_idx & context.buffer_size_mask;
            const flag_slot = &context.rw_flag[offset / VRB_ALIGN_SIZE];

            if (curr_rd_req_idx +% 1 == flag_slot.load(.acquire)) {
                const header = headerAt(context, offset);
                const total_size = loadTotalSize(header);

                if (context.is_mc) {
                    // 这个 CAS 只负责把记录分配给一个消费者；消费完成和缓冲区
                    // 复用通过 rw_flag 与 rd_cns_idx 发布。
                    if (context.consumer.rd_req_idx.cmpxchgWeak(curr_rd_req_idx, curr_rd_req_idx +% total_size, .monotonic, .monotonic)) |_| continue;
                } else {
                    context.consumer.rd_req_idx.store(curr_rd_req_idx +% total_size, .monotonic);
                }

                if (header.roll_flag != 0) {
                    flag_slot.store(curr_rd_req_idx +% 2, .release);
                    self.updateReadConsIndex();
                    continue;
                }

                std.debug.assert(header.check == MEM_CHECK_FLAG);
                std.debug.assert(tailCheckPtr(header).* == MEM_CHECK_FLAG);

                size.* = header.req_size;
                return chunkPtr(header);
            }

            if (curr_rd_req_idx != context.consumer.rd_req_idx.load(.monotonic)) continue;
            return null;
        }
    }

    pub fn readRequest(self: *VarRingBuffer, size: *u32) ?[*]u8 {
        return self.readRequestCore(size);
    }

    inline fn readConsumeCore(self: *VarRingBuffer, offset: u32, validate: bool) void {
        const context = &self.context;
        const flag_slot = &context.rw_flag[offset / VRB_ALIGN_SIZE];
        const flag = flag_slot.load(.monotonic);
        if (validate and (flag & context.buffer_size_mask) != ((offset +% 1) & context.buffer_size_mask)) return;

        const header = headerAt(context, offset);
        if (validate) {
            if (header.check != MEM_CHECK_FLAG) return;
            if (@as(u64, offset) + @sizeOf(ElmntHeader) + header.req_size + @sizeOf(u32) > context.buffer_size) return;
            if (tailCheckPtr(header).* != MEM_CHECK_FLAG) return;
        } else {
            std.debug.assert(header.check == MEM_CHECK_FLAG);
            std.debug.assert(tailCheckPtr(header).* == MEM_CHECK_FLAG);
        }

        countDec(context);
        flag_slot.store(flag +% 1, .release);
        self.updateReadConsIndex();
    }

    pub fn readConsume(self: *VarRingBuffer, chunk: [*]u8) void {
        const offset = self.checkedChunkOffset(chunk) orelse return;
        self.readConsumeCore(offset, true);
    }

    inline fn offsetOfChunk(self: *VarRingBuffer, chunk: [*]u8) u32 {
        const header = headerFromChunk(chunk);
        return @intCast(@intFromPtr(header) - @intFromPtr(self.context.buffer.ptr));
    }

    pub fn put(self: *VarRingBuffer, data: [*]u8, size: u32) !void {
        const context = &self.context;
        if (size > context.buffer_size) return error.PutFail;
        const chunk = self.writeRequestCore(size) orelse return error.PutFail;
        if (size > 0) @memcpy(chunk[0..size], data[0..size]);
        self.writeProduceCore(self.offsetOfChunk(chunk), false);
    }

    pub fn get(self: *VarRingBuffer, buff: [*]u8, size: u32) !void {
        var chunk_size: u32 = 0;
        const chunk = self.readRequestCore(&chunk_size) orelse return error.GetFail;
        const offset = self.offsetOfChunk(chunk);
        if (chunk_size > size) {
            self.readConsumeCore(offset, false);
            return error.GetFail;
        }
        if (chunk_size > 0) @memcpy(buff[0..chunk_size], chunk[0..chunk_size]);
        self.readConsumeCore(offset, false);
    }

    pub fn count(self: *VarRingBuffer) u32 {
        const context = &self.context;
        if (context.type == .none) {
            return context.producer.produced_count.raw -% context.consumer.consumed_count.raw;
        }
        const max_count = context.buffer_size / VRB_ALIGN_SIZE;
        var retry: usize = 0;
        while (retry < 8) : (retry += 1) {
            const consumed = context.consumer.consumed_count.load(.monotonic);
            const produced = context.producer.produced_count.load(.monotonic);
            const diff = produced -% consumed;
            if (diff <= max_count) return diff;
        }
        return max_count;
    }

    pub fn isEmpty(self: *VarRingBuffer) bool {
        return self.count() == 0;
    }
};
