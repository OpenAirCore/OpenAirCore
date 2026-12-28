//! Generic FIFO queues used for inter-layer message passing.

const std = @import("std");

/// Allocator-backed FIFO message queue.
///
/// Each layer owns its own queues, keeping message ownership explicit instead
/// of relying on global ring buffers.
pub fn Queue(comptime T: type) type {
    return struct {
        const Self = @This();

        items: std.ArrayList(T) = .empty,

        /// Releases all queued messages and resets the queue.
        pub fn deinit(self: *Self, allocator: std.mem.Allocator) void {
            self.items.deinit(allocator);
            self.* = .{};
        }

        /// Appends a message to the back of the queue.
        pub fn push(self: *Self, allocator: std.mem.Allocator, message: T) !void {
            try self.items.append(allocator, message);
        }

        /// Removes and returns the oldest message, or null when empty.
        pub fn pop(self: *Self) ?T {
            if (self.items.items.len == 0) return null;
            return self.items.orderedRemove(0);
        }

        /// Returns the number of queued messages.
        pub fn len(self: *const Self) usize {
            return self.items.items.len;
        }

        /// Returns true when the queue contains no messages.
        pub fn isEmpty(self: *const Self) bool {
            return self.items.items.len == 0;
        }
    };
}

test "queue preserves FIFO order" {
    const allocator = std.testing.allocator;
    var queue = Queue(u32){};
    defer queue.deinit(allocator);

    try std.testing.expect(queue.isEmpty());
    try queue.push(allocator, 1);
    try queue.push(allocator, 2);
    try std.testing.expectEqual(@as(usize, 2), queue.len());
    try std.testing.expectEqual(@as(?u32, 1), queue.pop());
    try std.testing.expectEqual(@as(?u32, 2), queue.pop());
    try std.testing.expectEqual(@as(?u32, null), queue.pop());
}
