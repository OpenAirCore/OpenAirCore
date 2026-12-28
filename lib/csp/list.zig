const std = @import("std");

/// Intrusive doubly linked list node/head.
pub const List = struct {
    next: ?*List = null,
    prev: ?*List = null,

    pub fn init(self: *List) void {
        self.next = self;
        self.prev = self;
    }

    pub fn final(self: *List) void {
        while (!self.empty()) {
            const node = self.next.?;
            node.del();
        }
        self.init();
    }

    pub fn add(self: *List, node: *List) void {
        if (self == node) return;
        const next = self.next orelse self;
        insertBetween(self, next, node);
    }

    pub fn addTail(self: *List, node: *List) void {
        if (self == node) return;
        const prev = self.prev orelse self;
        insertBetween(prev, self, node);
    }

    pub fn del(self: *List) void {
        if (self.next == self and self.prev == self) return;
        const prev = self.prev orelse return;
        const next = self.next orelse return;
        next.prev = prev;
        prev.next = next;
        self.next = null;
        self.prev = null;
    }

    pub fn splice(self: *List, other: *List) void {
        if (self == other or other.empty()) return;
        if (self.empty()) {
            self.next = other.next;
            self.prev = other.prev;
            other.next.?.prev = self;
            other.prev.?.next = self;
        } else {
            self.prev.?.next = other.next;
            other.next.?.prev = self.prev;
            other.prev.?.next = self;
            self.prev = other.prev;
        }
        other.init();
    }

    pub fn empty(self: *const List) bool {
        return (self.next orelse self) == self;
    }

    pub fn length(self: *const List) usize {
        var count: usize = 0;
        var cur = self.next orelse return 0;
        while (cur != self) : (cur = cur.next orelse break) {
            count += 1;
        }
        return count;
    }

    fn insertBetween(prev: *List, next: *List, node: *List) void {
        next.prev = node;
        node.next = next;
        node.prev = prev;
        prev.next = node;
    }

    fn merge(cmp: anytype, a_in: ?*List, b_in: ?*List) ?*List {
        var a = a_in;
        var b = b_in;
        var head = List{};
        var tail: *List = &head;
        while (a != null and b != null) {
            if (cmp(a.?, b.?) <= 0) {
                tail.next = a;
                a = a.?.next;
            } else {
                tail.next = b;
                b = b.?.next;
            }
            tail = tail.next.?;
        }
        tail.next = if (a != null) a else b;
        return head.next;
    }

    fn mergeAndRestore(cmp: anytype, list: *List, a_in: ?*List, b_in: ?*List) void {
        var a = a_in;
        var b = b_in;
        var tail: *List = list;
        while (a != null and b != null) {
            if (cmp(a.?, b.?) <= 0) {
                tail.next = a;
                a.?.prev = tail;
                a = a.?.next;
            } else {
                tail.next = b;
                b.?.prev = tail;
                b = b.?.next;
            }
            tail = tail.next.?;
        }
        tail.next = if (a != null) a else b;
        while (true) {
            tail.next.?.prev = tail;
            tail = tail.next.?;
            if (tail.next == null) break;
        }
        tail.next = list;
        list.prev = tail;
    }

    /// Stable merge sort. `cmp` returns <0, 0, >0 like strcmp.
    pub fn sort(self: *List, cmp: anytype) void {
        if (self.empty()) return;
        const max_bits = 64;
        var part: [max_bits + 1]?*List = @splat(null);
        var max_lev: usize = 0;
        self.prev.?.next = null;
        var list_tmp: ?*List = self.next;
        while (list_tmp != null) {
            var cur: ?*List = list_tmp;
            list_tmp = list_tmp.?.next;
            cur.?.next = null;
            var lev: usize = 0;
            while (lev < part.len and part[lev] != null) : (lev += 1) {
                cur = merge(cmp, part[lev], cur);
                part[lev] = null;
            }
            if (lev >= part.len) lev = part.len - 1;
            if (lev > max_lev) max_lev = lev;
            part[lev] = cur;
        }
        var lev: usize = 0;
        while (lev < max_lev) : (lev += 1) {
            if (part[lev] != null) list_tmp = merge(cmp, part[lev], list_tmp);
        }
        mergeAndRestore(cmp, self, part[max_lev], list_tmp);
    }

    pub const Iterator = struct {
        head: *const List,
        curr: ?*List,

        pub fn next(self: *Iterator) ?*List {
            const cur = self.curr orelse return null;
            if (cur == self.head) {
                self.curr = null;
                return null;
            }
            self.curr = cur.next;
            return cur;
        }
    };

    pub fn iterator(self: *const List) Iterator {
        return .{ .head = self, .curr = self.next };
    }
};
