const std = @import("std");
const cmn = @import("misc.zig");

const Allocator = std.mem.Allocator;

pub const Type = enum { none, spsc, spmc, mpsc, mpmc };

const INVALID_INDEX: u32 = 0x8000_0000;
const INDEX_DEQUEUE: u32 = 0x4000_0000;

const Context = struct {
    allocator: Allocator,
    type: Type,
    capacity: u32,
    count: std.atomic.Value(u32),
    head: std.atomic.Value(u64),
    nodes: []std.atomic.Value(u32),
};

fn packHead(next_idx: u32, aba_ver: u32) u64 {
    return (@as(u64, aba_ver) << 32) | next_idx;
}

fn unpackNext(head: u64) u32 {
    return @truncate(head);
}

fn unpackAba(head: u64) u32 {
    return @truncate(head >> 32);
}

/// Lock-free LIFO stack of reusable integer indices.
pub const Lifo = struct {
    pub const Options = struct {
        type: Type = .none,
        capacity: u32 = undefined,
    };

    context: Context,

    pub fn init(allocator: Allocator, options: Options) !Lifo {
        if (options.capacity < 1) return error.CapacityTooSmall;
        if (options.capacity >= INDEX_DEQUEUE) return error.CapacityTooBig;

        const nodes = try allocator.alloc(std.atomic.Value(u32), options.capacity);
        errdefer allocator.free(nodes);

        var i: u32 = 0;
        while (i < options.capacity) : (i += 1) {
            const next: u32 = if (i + 1 < options.capacity) i + 1 else INVALID_INDEX;
            nodes[i] = std.atomic.Value(u32).init(next);
        }

        return .{ .context = .{
            .allocator = allocator,
            .type = options.type,
            .capacity = options.capacity,
            .count = std.atomic.Value(u32).init(options.capacity),
            .head = std.atomic.Value(u64).init(packHead(0, 0)),
            .nodes = nodes,
        } };
    }

    pub fn deinit(self: *Lifo) void {
        self.context.allocator.free(self.context.nodes);
    }

    pub fn put(self: *Lifo, index: u32) !void {
        if (index >= self.context.capacity) return error.IndexLargerThanCapacity;

        const node = &self.context.nodes[index];
        while (true) {
            const bits = node.load(.monotonic);
            if ((bits & INDEX_DEQUEUE) == 0) return error.NodeAlreadyInLifo;
            if (node.cmpxchgWeak(bits, bits & ~INDEX_DEQUEUE, .monotonic, .monotonic) == null) break;
        }

        while (true) {
            const old_head = self.context.head.load(.acquire);
            const old_next = unpackNext(old_head);
            node.store(old_next, .monotonic);
            const new_head = packHead(index, unpackAba(old_head) +% 1);
            if (self.context.head.cmpxchgWeak(old_head, new_head, .release, .monotonic) == null) break;
        }
        _ = self.context.count.fetchAdd(1, .monotonic);
    }

    pub fn get(self: *Lifo) !u32 {
        while (true) {
            const old_head = self.context.head.load(.acquire);
            const old_next = unpackNext(old_head);
            if ((old_next & INVALID_INDEX) != 0) return error.LifoIsEmpty;

            const next_next = self.context.nodes[old_next].load(.acquire);
            const new_head = packHead(next_next, unpackAba(old_head) +% 1);
            if (self.context.head.cmpxchgWeak(old_head, new_head, .release, .monotonic) == null) {
                _ = self.context.nodes[old_next].fetchOr(INDEX_DEQUEUE, .monotonic);
                _ = self.context.count.fetchSub(1, .monotonic);
                return old_next;
            }
        }
    }

    pub fn count(self: *Lifo) u32 {
        return self.context.count.load(.monotonic);
    }

    pub fn isEmpty(self: *Lifo) bool {
        return self.count() == 0;
    }

    pub fn capacity(self: *Lifo) u32 {
        return self.context.capacity;
    }
};
