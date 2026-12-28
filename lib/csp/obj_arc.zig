const std = @import("std");

/// Atomic reference counter.
pub const ObjArc = struct {
    ref_count: std.atomic.Value(i32),

    pub fn init(initial_count: i32) ObjArc {
        return .{ .ref_count = std.atomic.Value(i32).init(initial_count) };
    }

    pub fn incCount(self: *ObjArc) i32 {
        return self.ref_count.fetchAdd(1, .monotonic);
    }

    pub fn decCount(self: *ObjArc) i32 {
        return self.ref_count.fetchSub(1, .monotonic);
    }

    pub fn count(self: *const ObjArc) i32 {
        return self.ref_count.load(.monotonic);
    }
};
