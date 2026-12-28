const std = @import("std");

const Allocator = std.mem.Allocator;

pub const event_handle_t = *const fn (state_id: u32, event_id: u32, event_date: ?[*]u8, context: ?[*]u8) u32;

const FsmTrans = struct {
    ret_value: u32,
    new_state: u32,
};

const FsmEvent = struct {
    allocator: Allocator,
    event_id: u32,
    event_handle: event_handle_t,
    trans_table: std.AutoHashMap(u32, *FsmTrans),

    fn init(allocator: Allocator, event_id: u32, event_handle: event_handle_t) FsmEvent {
        return .{
            .allocator = allocator,
            .event_id = event_id,
            .event_handle = event_handle,
            .trans_table = std.AutoHashMap(u32, *FsmTrans).init(allocator),
        };
    }

    fn deinit(self: *FsmEvent) void {
        var iter = self.trans_table.valueIterator();
        while (iter.next()) |trans_ptr| {
            self.allocator.destroy(trans_ptr.*);
        }
        self.trans_table.deinit();
    }
};

const FsmState = struct {
    allocator: Allocator,
    state_id: u32,
    default_event_handle: ?*FsmEvent = null,
    event_table: std.AutoHashMap(u32, *FsmEvent),

    fn init(allocator: Allocator, state_id: u32) FsmState {
        return .{
            .allocator = allocator,
            .state_id = state_id,
            .default_event_handle = null,
            .event_table = std.AutoHashMap(u32, *FsmEvent).init(allocator),
        };
    }

    fn deinit(self: *FsmState) void {
        var iter = self.event_table.valueIterator();
        while (iter.next()) |event_ptr| {
            event_ptr.*.deinit();
            self.allocator.destroy(event_ptr.*);
        }
        self.event_table.deinit();
        if (self.default_event_handle) |default_event| {
            default_event.deinit();
            self.allocator.destroy(default_event);
        }
    }
};

pub const FsmInst = struct {
    fsm: *Fsm,
    curr_state: *FsmState,

    pub fn reset(self: *FsmInst) void {
        self.curr_state = self.fsm.init_state.?;
    }

    pub fn state(self: *FsmInst) u32 {
        return self.curr_state.state_id;
    }

    pub fn handleEvent(self: *FsmInst, event_id: u32, event_date: ?[*]u8, context: ?[*]u8) !void {
        const fsm_event = self.curr_state.event_table.get(event_id) orelse
            self.curr_state.default_event_handle orelse return error.EventError;
        const ret_value = fsm_event.event_handle(self.curr_state.state_id, event_id, event_date, context);
        const fsm_trans = fsm_event.trans_table.get(ret_value) orelse return error.TransError;
        const fsm_state = self.fsm.state_table.get(fsm_trans.new_state) orelse return error.StateError;
        self.curr_state = fsm_state;
    }
};

pub const Fsm = struct {
    occur_error: bool = false,
    allocator: Allocator,
    init_state: ?*FsmState = null,
    curr_state: *FsmState = undefined,
    has_curr_state: bool = false,
    curr_event: *FsmEvent = undefined,
    has_curr_event: bool = false,
    state_table: std.AutoHashMap(u32, *FsmState),

    pub fn init(allocator: Allocator) Fsm {
        return .{
            .allocator = allocator,
            .state_table = std.AutoHashMap(u32, *FsmState).init(allocator),
        };
    }

    pub fn deinit(self: *Fsm) void {
        var iter = self.state_table.valueIterator();
        while (iter.next()) |state_ptr| {
            state_ptr.*.deinit();
            self.allocator.destroy(state_ptr.*);
        }
        self.state_table.deinit();
    }

    pub fn newInst(self: *Fsm) FsmInst {
        return .{
            .fsm = self,
            .curr_state = self.init_state.?,
        };
    }

    pub fn addState(self: *Fsm, state_id: u32) *Fsm {
        if (self.occur_error) return self;
        const fsm_state = self.allocator.create(FsmState) catch {
            self.occur_error = true;
            return self;
        };
        fsm_state.* = FsmState.init(self.allocator, state_id);
        if (self.state_table.contains(state_id)) {
            fsm_state.deinit();
            self.allocator.destroy(fsm_state);
            self.occur_error = true;
            return self;
        }
        self.state_table.put(state_id, fsm_state) catch {
            fsm_state.deinit();
            self.allocator.destroy(fsm_state);
            self.occur_error = true;
            return self;
        };
        self.curr_state = fsm_state;
        self.has_curr_state = true;
        if (self.init_state == null) self.init_state = fsm_state;
        return self;
    }

    pub fn setDefault(self: *Fsm, event_handle: event_handle_t) *Fsm {
        if (self.occur_error or !self.has_curr_state) {
            self.occur_error = true;
            return self;
        }
        const fsm_event = self.allocator.create(FsmEvent) catch {
            self.occur_error = true;
            return self;
        };
        fsm_event.* = FsmEvent.init(self.allocator, 0xffffffff, event_handle);
        if (self.curr_state.default_event_handle) |old| {
            old.deinit();
            self.allocator.destroy(old);
        }
        self.curr_state.default_event_handle = fsm_event;
        self.curr_event = fsm_event;
        self.has_curr_event = true;
        return self;
    }

    pub fn addEvent(self: *Fsm, event_id: u32, event_handle: event_handle_t) *Fsm {
        if (self.occur_error or !self.has_curr_state) {
            self.occur_error = true;
            return self;
        }
        const fsm_event = self.allocator.create(FsmEvent) catch {
            self.occur_error = true;
            return self;
        };
        fsm_event.* = FsmEvent.init(self.allocator, event_id, event_handle);
        const gop = self.curr_state.event_table.getOrPut(event_id) catch {
            fsm_event.deinit();
            self.allocator.destroy(fsm_event);
            self.occur_error = true;
            return self;
        };
        if (gop.found_existing) {
            const old = gop.value_ptr.*;
            gop.value_ptr.* = fsm_event;
            old.deinit();
            self.allocator.destroy(old);
        } else {
            gop.value_ptr.* = fsm_event;
        }
        self.curr_event = fsm_event;
        self.has_curr_event = true;
        return self;
    }

    pub fn addTrans(self: *Fsm, ret_value: u32, new_state: u32) *Fsm {
        if (self.occur_error or !self.has_curr_event) {
            self.occur_error = true;
            return self;
        }
        const fsm_trans = self.allocator.create(FsmTrans) catch {
            self.occur_error = true;
            return self;
        };
        fsm_trans.* = .{ .ret_value = ret_value, .new_state = new_state };
        const gop = self.curr_event.trans_table.getOrPut(ret_value) catch {
            self.allocator.destroy(fsm_trans);
            self.occur_error = true;
            return self;
        };
        if (gop.found_existing) self.allocator.destroy(gop.value_ptr.*);
        gop.value_ptr.* = fsm_trans;
        return self;
    }

    pub fn check(self: *Fsm) !*Fsm {
        if (self.occur_error) return error.CheckFail;
        return self;
    }
};
