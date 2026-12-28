const std = @import("std");

const Allocator = std.mem.Allocator;

pub const TimerType = enum { once, loop };
pub const TimerState = enum { stop, start, timeout };
pub const Callback = *const fn (arg: ?*anyopaque) void;

pub const Timer = struct {
    allocator: Allocator,
    wheel: ?*WheelTimer = null,
    slot: ?usize = null,
    timer_type: TimerType = .once,
    state: TimerState = .stop,
    delay: u32 = 0,
    rounds: u32 = 0,
    callback: ?Callback = null,
    arg: ?*anyopaque = null,
};

pub const WheelTimer = struct {
    allocator: Allocator,
    name: ?[]const u8 = null,
    clock: u32 = 0,
    wheel_size: u32,
    wheel_mask: u32,
    wheel_shift: u5,
    slots: []std.ArrayList(*Timer),

    pub fn init(allocator: Allocator, name: ?[]const u8, wheel_size_in: u32) !WheelTimer {
        if (wheel_size_in == 0) return error.InvalidWheelSize;
        var wheel_size: u32 = 1;
        var shift: u5 = 0;
        while (wheel_size < wheel_size_in) {
            wheel_size <<= 1;
            shift += 1;
        }
        const slots = try allocator.alloc(std.ArrayList(*Timer), wheel_size);
        errdefer allocator.free(slots);
        for (slots) |*slot| slot.* = .empty;
        return .{
            .allocator = allocator,
            .name = name,
            .wheel_size = wheel_size,
            .wheel_mask = wheel_size - 1,
            .wheel_shift = shift,
            .slots = slots,
        };
    }

    pub fn deinit(self: *WheelTimer) void {
        for (self.slots) |*slot| {
            for (slot.items) |timer| {
                timer.wheel = null;
                timer.slot = null;
                timer.state = .stop;
            }
            slot.deinit(self.allocator);
        }
        self.allocator.free(self.slots);
    }

    pub fn createTimer(self: *WheelTimer) !*Timer {
        const timer = try self.allocator.create(Timer);
        timer.* = .{
            .allocator = self.allocator,
            .timer_type = .once,
            .state = .stop,
        };
        return timer;
    }

    pub fn destroyTimer(self: *WheelTimer, timer: *Timer) void {
        self.stopTimer(timer);
        self.allocator.destroy(timer);
    }

    pub fn stopTimer(self: *WheelTimer, timer: *Timer) void {
        if (timer.wheel != null and timer.slot != null) {
            const slot = &self.slots[timer.slot.?];
            for (slot.items, 0..) |item, idx| {
                if (item == timer) {
                    _ = slot.swapRemove(idx);
                    break;
                }
            }
        }
        timer.state = .stop;
        timer.slot = null;
        timer.wheel = null;
    }

    pub fn startTimer(self: *WheelTimer, timer: *Timer, callback: Callback, arg: ?*anyopaque, timer_type: TimerType, delay: u32) !void {
        if (delay == 0) return error.InvalidDelay;
        self.stopTimer(timer);
        timer.timer_type = timer_type;
        timer.delay = delay;
        timer.callback = callback;
        timer.arg = arg;
        timer.state = .start;
        timer.wheel = self;
        timer.rounds = (delay >> self.wheel_shift) + (if ((delay & self.wheel_mask) != 0) @as(u32, 1) else 0);
        const target = (self.clock +% delay) & self.wheel_mask;
        timer.slot = target;
        try self.slots[target].append(self.allocator, timer);
    }

    pub fn timerState(_: *WheelTimer, timer: *Timer) TimerState {
        return timer.state;
    }

    pub fn run(self: *WheelTimer, step: u32) void {
        var loop: u32 = 0;
        while (loop < step) : (loop += 1) {
            self.clock +%= 1;
            const slot_idx: usize = self.clock & self.wheel_mask;
            var current = self.slots[slot_idx];
            self.slots[slot_idx] = .empty;
            defer current.deinit(self.allocator);

            var carry: std.ArrayList(*Timer) = .empty;
            defer carry.deinit(self.allocator);
            var restart: std.ArrayList(*Timer) = .empty;
            defer restart.deinit(self.allocator);

            for (current.items) |timer| {
                timer.slot = null;
                if (timer.rounds > 0) timer.rounds -= 1;
                if (timer.rounds > 0) {
                    carry.append(self.allocator, timer) catch continue;
                    continue;
                }
                timer.state = .timeout;
                if (timer.callback) |cb| cb(timer.arg);
                if (timer.timer_type == .loop and timer.state == .timeout) {
                    restart.append(self.allocator, timer) catch continue;
                }
            }

            for (carry.items) |timer| {
                if (timer.state == .start and timer.wheel == self) {
                    timer.slot = slot_idx;
                    self.slots[slot_idx].append(self.allocator, timer) catch {};
                }
            }
            for (restart.items) |timer| {
                if (timer.state == .timeout) {
                    self.startTimer(timer, timer.callback.?, timer.arg, timer.timer_type, timer.delay) catch {};
                }
            }
        }
    }
};
