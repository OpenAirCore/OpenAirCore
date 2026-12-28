const std = @import("std");
const cmn = @import("misc.zig");

const Allocator = std.mem.Allocator;

pub const Type = enum { none, spsc };

const ProducerState = struct {
    wr_idx: std.atomic.Value(u32),
    wr_pending: bool = false,
    wr_pending_idx: u32 = 0,
};

const ConsumerState = struct {
    rd_idx: std.atomic.Value(u32),
    rd_pending: bool = false,
    rd_pending_idx: u32 = 0,
};

const Context = struct {
    allocator: Allocator,
    type: Type,
    buffer: []u8,
    buffer_size: u32,
    elmnt_num: u32,
    elmnt_num_mask: u32,
    elmnt_size: u32,
    elmnt_pow2_size: u32,
    elmnt_size_shift: u5,
    producer: ProducerState align(64),
    consumer: ConsumerState align(64),
};

fn slotPtr(context: *Context, idx: u32) [*]u8 {
    const offset = @as(usize, idx & context.elmnt_num_mask) << context.elmnt_size_shift;
    return @ptrFromInt(@intFromPtr(context.buffer.ptr) + offset);
}

inline fn loadWrForWrite(context: *const Context) u32 {
    if (context.type == .none) return context.producer.wr_idx.raw;
    return context.producer.wr_idx.load(.monotonic);
}

inline fn loadRdForWrite(context: *const Context) u32 {
    if (context.type == .none) return context.consumer.rd_idx.raw;
    return context.consumer.rd_idx.load(.acquire);
}

inline fn loadRdForRead(context: *const Context) u32 {
    if (context.type == .none) return context.consumer.rd_idx.raw;
    return context.consumer.rd_idx.load(.monotonic);
}

inline fn loadWrForRead(context: *const Context) u32 {
    if (context.type == .none) return context.producer.wr_idx.raw;
    return context.producer.wr_idx.load(.acquire);
}

inline fn storeWr(context: *Context, value: u32) void {
    if (context.type == .none) {
        context.producer.wr_idx.raw = value;
    } else {
        context.producer.wr_idx.store(value, .release);
    }
}

inline fn storeRd(context: *Context, value: u32) void {
    if (context.type == .none) {
        context.consumer.rd_idx.raw = value;
    } else {
        context.consumer.rd_idx.store(value, .release);
    }
}

/// Simple fixed-size ring buffer with zero-copy access for NONE/SPSC.
pub const SimpleRingBuffer = struct {
    pub const Options = struct {
        type: Type = .none,
        data_num: u32 = undefined,
        data_size: u32 = undefined,
    };

    context: Context,

    pub fn init(allocator: Allocator, options: Options) !SimpleRingBuffer {
        if (!cmn.isPower2(options.data_num)) return error.DataNumIsNotPow2;
        if (options.data_size == 0) return error.DataSizeIsZero;
        if (options.data_size > (@as(u32, 1) << 31)) return error.DataSizeTooLarge;

        var elmnt_size_shift: u5 = 0;
        while ((@as(u64, 1) << elmnt_size_shift) < options.data_size) : (elmnt_size_shift += 1) {}
        const elmnt_pow2_size: u32 = @intCast(@as(u64, 1) << elmnt_size_shift);

        const buffer_size_u64 = std.math.mul(u64, options.data_num, elmnt_pow2_size) catch return error.BufferSizeOverflow;
        if (buffer_size_u64 > std.math.maxInt(u32)) return error.BufferSizeOverflow;
        const buffer_size: u32 = @intCast(buffer_size_u64);

        const buffer = try allocator.alloc(u8, buffer_size);
        errdefer allocator.free(buffer);

        return .{ .context = .{
            .allocator = allocator,
            .type = options.type,
            .buffer = buffer,
            .buffer_size = buffer_size,
            .elmnt_num = options.data_num,
            .elmnt_num_mask = options.data_num - 1,
            .elmnt_size = options.data_size,
            .elmnt_pow2_size = elmnt_pow2_size,
            .elmnt_size_shift = elmnt_size_shift,
            .producer = .{ .wr_idx = std.atomic.Value(u32).init(0) },
            .consumer = .{ .rd_idx = std.atomic.Value(u32).init(0) },
        } };
    }

    pub fn deinit(self: *SimpleRingBuffer) void {
        self.context.allocator.free(self.context.buffer);
    }

    pub fn writeRequest(self: *SimpleRingBuffer, size: u32) ?[*]u8 {
        const context = &self.context;
        if (context.producer.wr_pending) return null;
        if (size > context.elmnt_size) return null;

        var wr_idx: u32 = undefined;
        var rd_idx: u32 = undefined;
        if (context.type == .none) {
            wr_idx = context.producer.wr_idx.raw;
            rd_idx = context.consumer.rd_idx.raw;
        } else {
            wr_idx = context.producer.wr_idx.load(.monotonic);
            rd_idx = context.consumer.rd_idx.load(.acquire);
        }
        if (wr_idx -% rd_idx >= context.elmnt_num) return null;

        context.producer.wr_pending = true;
        context.producer.wr_pending_idx = wr_idx;
        return slotPtr(context, wr_idx);
    }

    inline fn writeProduceInternal(self: *SimpleRingBuffer) void {
        const context = &self.context;
        storeWr(context, context.producer.wr_pending_idx +% 1);
        context.producer.wr_pending = false;
    }

    pub fn writeProduce(self: *SimpleRingBuffer, chunk: [*]u8) void {
        const context = &self.context;
        if (!context.producer.wr_pending) return;
        if (@intFromPtr(chunk) != @intFromPtr(slotPtr(context, context.producer.wr_pending_idx))) return;
        self.writeProduceInternal();
    }

    pub fn readRequest(self: *SimpleRingBuffer, size: *u32) ?[*]u8 {
        const context = &self.context;
        if (context.consumer.rd_pending) return null;

        var rd_idx: u32 = undefined;
        var wr_idx: u32 = undefined;
        if (context.type == .none) {
            rd_idx = context.consumer.rd_idx.raw;
            wr_idx = context.producer.wr_idx.raw;
        } else {
            rd_idx = context.consumer.rd_idx.load(.monotonic);
            wr_idx = context.producer.wr_idx.load(.acquire);
        }
        if (rd_idx == wr_idx) return null;

        size.* = context.elmnt_size;
        context.consumer.rd_pending = true;
        context.consumer.rd_pending_idx = rd_idx;
        return slotPtr(context, rd_idx);
    }

    inline fn readConsumeInternal(self: *SimpleRingBuffer) void {
        const context = &self.context;
        storeRd(context, context.consumer.rd_pending_idx +% 1);
        context.consumer.rd_pending = false;
    }

    pub fn readConsume(self: *SimpleRingBuffer, chunk: [*]u8) void {
        const context = &self.context;
        if (!context.consumer.rd_pending) return;
        if (@intFromPtr(chunk) != @intFromPtr(slotPtr(context, context.consumer.rd_pending_idx))) return;
        self.readConsumeInternal();
    }

    pub fn put(self: *SimpleRingBuffer, data: [*]u8, size: u32) !void {
        const context = &self.context;
        if (context.producer.wr_pending) return error.PutFail;
        if (size > context.elmnt_size) return error.PutFail;

        var wr_idx: u32 = undefined;
        var rd_idx: u32 = undefined;
        if (context.type == .none) {
            wr_idx = context.producer.wr_idx.raw;
            rd_idx = context.consumer.rd_idx.raw;
        } else {
            wr_idx = context.producer.wr_idx.load(.monotonic);
            rd_idx = context.consumer.rd_idx.load(.acquire);
        }
        if (wr_idx -% rd_idx >= context.elmnt_num) return error.PutFail;

        const chunk = slotPtr(context, wr_idx);
        if (size > 0) @memcpy(chunk[0..size], data[0..size]);
        const next_wr_idx = wr_idx +% 1;
        if (context.type == .none) {
            context.producer.wr_idx.raw = next_wr_idx;
        } else {
            context.producer.wr_idx.store(next_wr_idx, .release);
        }
    }

    pub fn get(self: *SimpleRingBuffer, buff: [*]u8, size: u32) !void {
        const context = &self.context;
        if (context.consumer.rd_pending) return error.GetFail;

        var rd_idx: u32 = undefined;
        var wr_idx: u32 = undefined;
        if (context.type == .none) {
            rd_idx = context.consumer.rd_idx.raw;
            wr_idx = context.producer.wr_idx.raw;
        } else {
            rd_idx = context.consumer.rd_idx.load(.monotonic);
            wr_idx = context.producer.wr_idx.load(.acquire);
        }
        if (rd_idx == wr_idx) return error.GetFail;
        if (context.elmnt_size > size) return error.GetFail;

        const chunk = slotPtr(context, rd_idx);
        if (context.elmnt_size > 0) @memcpy(buff[0..context.elmnt_size], chunk[0..context.elmnt_size]);
        const next_rd_idx = rd_idx +% 1;
        if (context.type == .none) {
            context.consumer.rd_idx.raw = next_rd_idx;
        } else {
            context.consumer.rd_idx.store(next_rd_idx, .release);
        }
    }

    fn elementStride(self: *SimpleRingBuffer, data_size: u32) !usize {
        const context = &self.context;
        if (data_size == context.elmnt_size) return context.elmnt_size;
        if (data_size == context.elmnt_pow2_size) return context.elmnt_pow2_size;
        return error.BatchPutFail;
    }

    pub fn batch_put(self: *SimpleRingBuffer, data_array: [*]u8, data_num: u32, date_size: u32) !u32 {
        const context = &self.context;
        if (context.producer.wr_pending) return error.BatchPutFail;
        const stride = self.elementStride(date_size) catch return error.BatchPutFail;

        const cnt = context.elmnt_num -% self.count();
        const wr_idx = loadWrForWrite(context);
        const real_put_num = @min(cnt, data_num);
        const wr_offset = wr_idx & context.elmnt_num_mask;
        const tail_avail = context.elmnt_num - wr_offset;
        const first_num = @min(real_put_num, tail_avail);
        const second_num = real_put_num - first_num;

        var i: u32 = 0;
        while (i < first_num) : (i += 1) {
            const slot = wr_offset + i;
            const dst = @as([*]u8, @ptrFromInt(@intFromPtr(context.buffer.ptr) + (@as(usize, slot) << context.elmnt_size_shift)));
            const src = @as([*]u8, @ptrFromInt(@intFromPtr(data_array) + @as(usize, i) * stride));
            @memcpy(dst[0..stride], src[0..stride]);
        }
        i = 0;
        while (i < second_num) : (i += 1) {
            const dst = @as([*]u8, @ptrFromInt(@intFromPtr(context.buffer.ptr) + (@as(usize, i) << context.elmnt_size_shift)));
            const src = @as([*]u8, @ptrFromInt(@intFromPtr(data_array) + @as(usize, first_num + i) * stride));
            @memcpy(dst[0..stride], src[0..stride]);
        }

        storeWr(context, wr_idx +% real_put_num);
        return real_put_num;
    }

    pub fn batch_get(self: *SimpleRingBuffer, data_array: [*]u8, data_num: u32, date_size: u32) !u32 {
        const context = &self.context;
        if (context.consumer.rd_pending) return error.BatchGetFail;
        const stride = self.elementStride(date_size) catch return error.BatchGetFail;

        const cnt = self.count();
        const rd_idx = loadRdForRead(context);
        const real_get_num = @min(cnt, data_num);
        const rd_offset = rd_idx & context.elmnt_num_mask;
        const tail_avail = context.elmnt_num - rd_offset;
        const first_num = @min(real_get_num, tail_avail);
        const second_num = real_get_num - first_num;

        var i: u32 = 0;
        while (i < first_num) : (i += 1) {
            const slot = rd_offset + i;
            const src = @as([*]u8, @ptrFromInt(@intFromPtr(context.buffer.ptr) + (@as(usize, slot) << context.elmnt_size_shift)));
            const dst = @as([*]u8, @ptrFromInt(@intFromPtr(data_array) + @as(usize, i) * stride));
            @memcpy(dst[0..stride], src[0..stride]);
        }
        i = 0;
        while (i < second_num) : (i += 1) {
            const src = @as([*]u8, @ptrFromInt(@intFromPtr(context.buffer.ptr) + (@as(usize, i) << context.elmnt_size_shift)));
            const dst = @as([*]u8, @ptrFromInt(@intFromPtr(data_array) + @as(usize, first_num + i) * stride));
            @memcpy(dst[0..stride], src[0..stride]);
        }

        storeRd(context, rd_idx +% real_get_num);
        return real_get_num;
    }

    pub fn count(self: *SimpleRingBuffer) u32 {
        const context = &self.context;
        if (context.type == .none) return context.producer.wr_idx.raw -% context.consumer.rd_idx.raw;
        const rd_idx = context.consumer.rd_idx.load(.acquire);
        const wr_idx = context.producer.wr_idx.load(.acquire);
        const cnt = wr_idx -% rd_idx;
        if (cnt > context.elmnt_num) {
            var retry: u32 = 0;
            while (retry < 4) : (retry += 1) {
                const r = context.consumer.rd_idx.load(.acquire);
                const w = context.producer.wr_idx.load(.acquire);
                const c = w -% r;
                if (c <= context.elmnt_num) return c;
            }
            return context.elmnt_num;
        }
        return cnt;
    }

    pub fn free_count(self: *SimpleRingBuffer) u32 {
        const context = &self.context;
        return context.elmnt_num -% self.count();
    }

    pub fn empty(self: *SimpleRingBuffer) bool {
        return self.count() == 0;
    }

    pub fn full(self: *SimpleRingBuffer) bool {
        return self.context.elmnt_num == self.count();
    }

    pub fn iterate(self: *SimpleRingBuffer) Iterator {
        const context = &self.context;
        var rd_idx: u32 = undefined;
        var wr_idx: u32 = undefined;
        if (context.type == .none) {
            rd_idx = context.consumer.rd_idx.raw;
            wr_idx = context.producer.wr_idx.raw;
        } else {
            rd_idx = context.consumer.rd_idx.load(.acquire);
            wr_idx = context.producer.wr_idx.load(.acquire);
        }
        return .{
            .ring = self,
            .wr_idx = wr_idx,
            .rd_idx = rd_idx,
        };
    }

    pub const Iterator = struct {
        wr_idx: u32 = undefined,
        rd_idx: u32 = undefined,
        ring: *SimpleRingBuffer = undefined,

        pub fn has_more(self: *const Iterator) bool {
            return self.wr_idx != self.rd_idx;
        }

        pub fn next(self: *Iterator, size: *u32) ?[*]u8 {
            const curr_rd_idx = self.rd_idx;
            if (curr_rd_idx == self.wr_idx) {
                size.* = 0;
                return null;
            }
            self.rd_idx +%= 1;
            size.* = self.ring.context.elmnt_size;
            return slotPtr(&self.ring.context, curr_rd_idx);
        }
    };
};
