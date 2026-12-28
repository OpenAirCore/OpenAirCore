const std = @import("std");

/// Generic open-addressing hash table with the operations of the original
/// CSP hash table, implemented in terms of Zig's AutoHashMap.
pub fn HashTable(comptime K: type, comptime V: type) type {
    return struct {
        const Self = @This();
        const Map = std.AutoHashMap(K, V);
        pub const KeyValue = struct { key: K, val: V };
        pub const Iterator = struct {
            iter: Map.Iterator,
            pending: ?KeyValue = null,
            loaded: bool = false,

            fn ensureLoaded(self: *Iterator) void {
                if (self.loaded) return;
                self.loaded = true;
                if (self.iter.next()) |kv| {
                    self.pending = .{ .key = kv.key_ptr.*, .val = kv.value_ptr.* };
                } else {
                    self.pending = null;
                }
            }

            pub fn hasMore(self: *Iterator) bool {
                self.ensureLoaded();
                return self.pending != null;
            }

            pub fn next(self: *Iterator) ?KeyValue {
                self.ensureLoaded();
                const result = self.pending;
                self.loaded = false;
                self.pending = null;
                return result;
            }
        };

        allocator: std.mem.Allocator,
        map: Map,
        removed_kv: KeyValue = undefined,

        pub fn init(allocator: std.mem.Allocator, init_capacity: usize) !Self {
            if (init_capacity == 0) return error.InvalidCapacity;
            var map = Map.init(allocator);
            try map.ensureTotalCapacity(@intCast(init_capacity));
            return .{ .allocator = allocator, .map = map };
        }

        pub fn deinit(self: *Self) void {
            self.map.deinit();
        }

        pub fn insert(self: *Self, key: K, val: V) !void {
            try self.map.put(key, val);
        }

        pub fn lookup(self: *Self, key: K) ?*V {
            return self.map.getPtr(key);
        }

        pub fn remove(self: *Self, key: K) ?*const KeyValue {
            if (self.map.fetchRemove(key)) |kv| {
                self.removed_kv = .{ .key = kv.key, .val = kv.value };
                return &self.removed_kv;
            }
            return null;
        }

        pub fn resize(self: *Self, new_capacity: usize) !void {
            if (new_capacity < self.map.count()) return error.InvalidCapacity;
            var new_map = Map.init(self.allocator);
            errdefer new_map.deinit();
            try new_map.ensureTotalCapacity(@intCast(new_capacity));
            var it = self.map.iterator();
            while (it.next()) |kv| {
                try new_map.put(kv.key_ptr.*, kv.value_ptr.*);
            }
            self.map.deinit();
            self.map = new_map;
        }

        pub fn capacity(self: *const Self) u32 {
            return @intCast(self.map.capacity());
        }

        pub fn count(self: *const Self) u32 {
            return @intCast(self.map.count());
        }

        pub fn iterator(self: *Self) Iterator {
            return .{ .iter = self.map.iterator() };
        }
    };
}
