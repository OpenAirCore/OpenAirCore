const std = @import("std");
const linux = std.os.linux;

const Allocator = std.mem.Allocator;

pub const Event = enum(u32) {
    in = 0,
    out = 1,
    err = 2,
    hup = 3,
    rd_hup = 4,
};

pub const EventHandle = *const fn (event: Event, fd: i32, data: ?*anyopaque) void;
pub const TimeoutHandle = *const fn (data: ?*anyopaque) void;

const event_table = [5]u32{
    linux.EPOLL.IN,
    linux.EPOLL.OUT,
    linux.EPOLL.ERR,
    linux.EPOLL.HUP,
    linux.EPOLL.RDHUP,
};

const Slot = struct {
    fd: i32 = -1,
    in_use: bool = false,
    events: u32 = 0,
    data: [5]?*anyopaque = @splat(null),
    handle: [5]?EventHandle = @splat(null),
};

pub const Poller = struct {
    allocator: Allocator,
    epfd: i32,
    slots: []Slot,
    events: []linux.epoll_event,
    timeout_data: ?*anyopaque = null,
    timeout_handle: ?TimeoutHandle = null,

    pub fn init(allocator: Allocator, fd_num_max: u32) !Poller {
        if (fd_num_max == 0) return error.InvalidParameter;
        const rc = linux.epoll_create1(linux.EPOLL.CLOEXEC);
        if (linux.errno(rc) != .SUCCESS) return error.EpollCreateFailed;
        const epfd: i32 = @intCast(rc);

        const slots = allocator.alloc(Slot, fd_num_max) catch |err| {
            _ = linux.close(epfd);
            return err;
        };
        errdefer allocator.free(slots);
        for (slots) |*slot| slot.* = .{};

        const events = allocator.alloc(linux.epoll_event, fd_num_max) catch |err| {
            allocator.free(slots);
            _ = linux.close(epfd);
            return err;
        };

        return .{
            .allocator = allocator,
            .epfd = epfd,
            .slots = slots,
            .events = events,
        };
    }

    pub fn deinit(self: *Poller) void {
        _ = linux.close(self.epfd);
        self.allocator.free(self.slots);
        self.allocator.free(self.events);
    }

    fn findSlot(self: *Poller, fd: i32) ?*Slot {
        for (self.slots) |*slot| {
            if (slot.in_use and slot.fd == fd) return slot;
        }
        return null;
    }

    fn allocSlot(self: *Poller) ?*Slot {
        for (self.slots) |*slot| {
            if (!slot.in_use) {
                slot.in_use = true;
                slot.events = 0;
                return slot;
            }
        }
        return null;
    }

    fn recycleSlot(slot: *Slot) void {
        slot.* = .{};
    }

    fn epollCtl(epfd: i32, op: u32, fd: i32, ev: *linux.epoll_event) !void {
        const rc = linux.epoll_ctl(epfd, op, fd, ev);
        if (linux.errno(rc) != .SUCCESS) return error.EpollCtlFailed;
    }

    pub fn add(self: *Poller, fd: i32, ev: Event, handle: EventHandle, data: ?*anyopaque) !void {
        if (fd < 0) return error.InvalidParameter;
        const idx = @backingInt(ev);
        var op: u32 = linux.EPOLL.CTL_ADD;
        var slot: *Slot = undefined;
        if (self.findSlot(fd)) |existing| {
            op = linux.EPOLL.CTL_MOD;
            slot = existing;
        } else {
            slot = self.allocSlot() orelse return error.SlotExhausted;
        }

        const old_events = slot.events;
        const old_handle = slot.handle[idx];
        const old_data = slot.data[idx];
        slot.fd = fd;
        slot.handle[idx] = handle;
        slot.data[idx] = data;
        slot.events |= event_table[idx];

        var event = linux.epoll_event{
            .events = slot.events,
            .data = .{ .ptr = @intFromPtr(slot) },
        };
        epollCtl(self.epfd, op, fd, &event) catch {
            if (op == linux.EPOLL.CTL_ADD) {
                recycleSlot(slot);
            } else {
                slot.events = old_events;
                slot.handle[idx] = old_handle;
                slot.data[idx] = old_data;
            }
            return error.EpollCtlFailed;
        };
    }

    pub fn rmvPollFd(self: *Poller, fd: i32) !void {
        if (fd < 0) return error.InvalidParameter;
        const slot = self.findSlot(fd) orelse return error.NotFound;
        var event = linux.epoll_event{ .events = 0, .data = .{ .ptr = 0 } };
        try epollCtl(self.epfd, linux.EPOLL.CTL_DEL, fd, &event);
        recycleSlot(slot);
    }

    pub fn rmvPollEvent(self: *Poller, fd: i32, ev: Event) !void {
        if (fd < 0) return error.InvalidParameter;
        const slot = self.findSlot(fd) orelse return error.NotFound;
        const idx = @backingInt(ev);
        const old_events = slot.events;
        slot.events &= ~event_table[idx];
        var event = linux.epoll_event{
            .events = slot.events,
            .data = .{ .ptr = @intFromPtr(slot) },
        };
        const op: u32 = if (slot.events == 0) linux.EPOLL.CTL_DEL else linux.EPOLL.CTL_MOD;
        epollCtl(self.epfd, op, fd, &event) catch {
            slot.events = old_events;
            return error.EpollCtlFailed;
        };
        if (op == linux.EPOLL.CTL_DEL) recycleSlot(slot);
    }

    pub fn addTimeOutHandle(self: *Poller, handle: TimeoutHandle, data: ?*anyopaque) void {
        self.timeout_handle = handle;
        self.timeout_data = data;
    }

    pub fn rmvTimeOutHandle(self: *Poller) void {
        self.timeout_handle = null;
        self.timeout_data = null;
    }

    pub fn poll(self: *Poller, timeout_ms: i32) !usize {
        const rc = linux.epoll_wait(self.epfd, self.events.ptr, @intCast(self.events.len), timeout_ms);
        if (linux.errno(rc) != .SUCCESS) return error.EpollWaitFailed;
        if (rc == 0) {
            if (self.timeout_handle) |h| h(self.timeout_data);
            return 0;
        }
        var i: usize = 0;
        while (i < rc) : (i += 1) {
            const event = &self.events[i];
            if (event.data.ptr == 0) continue;
            const slot: *Slot = @ptrFromInt(event.data.ptr);
            var eidx: usize = 0;
            while (eidx < event_table.len) : (eidx += 1) {
                if ((event.events & event_table[eidx]) == 0) continue;
                if (slot.handle[eidx]) |h| h(@fromBackingInt(@intCast(eidx)), slot.fd, slot.data[eidx]);
            }
            event.events = 0;
        }
        return rc;
    }
};
