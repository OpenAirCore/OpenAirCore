const std = @import("std");

const Allocator = std.mem.Allocator;
const io = std.Options.debug_io;

pub const TaskFunc = *const fn (arg: ?*anyopaque) void;

const Task = struct {
    func: TaskFunc,
    arg: ?*anyopaque,
};

const State = struct {
    allocator: Allocator,
    mutex: std.Io.Mutex = .init,
    cond: std.Io.Condition = .init,
    threads: []std.Thread,
    tasks: []?Task,
    queue_size: u32,
    head: u32 = 0,
    tail: u32 = 0,
    count: u32 = 0,
    shutting_down: bool = false,
};

fn worker(state: *State) void {
    state.mutex.lockUncancelable(io);
    defer state.mutex.unlock(io);
    while (true) {
        while (state.count == 0 and !state.shutting_down) {
            state.cond.wait(io, &state.mutex) catch {};
        }
        if (state.count == 0 and state.shutting_down) break;

        const task = state.tasks[state.head].?;
        state.tasks[state.head] = null;
        state.head = (state.head + 1) % state.queue_size;
        state.count -= 1;
        state.mutex.unlock(io);

        task.func(task.arg);

        state.mutex.lockUncancelable(io);
    }
}

pub const ThreadPool = struct {
    allocator: Allocator,
    state: *State,

    pub fn init(allocator: Allocator, thread_num: u32, queue_size: u32) !ThreadPool {
        if (thread_num == 0 or queue_size == 0) return error.InvalidParameter;
        const state = try allocator.create(State);
        errdefer allocator.destroy(state);

        const threads = try allocator.alloc(std.Thread, thread_num);
        errdefer allocator.free(threads);

        const tasks = try allocator.alloc(?Task, queue_size);
        errdefer allocator.free(tasks);
        @memset(tasks, null);

        state.* = .{
            .allocator = allocator,
            .threads = threads,
            .tasks = tasks,
            .queue_size = queue_size,
        };

        var spawned: usize = 0;
        while (spawned < thread_num) : (spawned += 1) {
            threads[spawned] = std.Thread.spawn(.{}, worker, .{state}) catch {
                state.mutex.lockUncancelable(io);
                state.shutting_down = true;
                state.cond.broadcast(io);
                state.mutex.unlock(io);
                for (threads[0..spawned]) |t| t.join();
                allocator.free(tasks);
                allocator.free(threads);
                allocator.destroy(state);
                return error.ThreadSpawnFailed;
            };
        }
        return .{ .allocator = allocator, .state = state };
    }

    pub fn deinit(self: *ThreadPool) void {
        const state = self.state;
        state.mutex.lockUncancelable(io);
        state.shutting_down = true;
        state.cond.broadcast(io);
        state.mutex.unlock(io);
        for (state.threads) |t| t.join();
        self.allocator.free(state.tasks);
        self.allocator.free(state.threads);
        self.allocator.destroy(state);
    }

    pub fn push(self: *ThreadPool, func: TaskFunc, arg: ?*anyopaque) !void {
        const state = self.state;
        state.mutex.lockUncancelable(io);
        defer state.mutex.unlock(io);
        if (state.shutting_down or state.count >= state.queue_size) return error.QueueFull;
        state.tasks[state.tail] = .{ .func = func, .arg = arg };
        state.tail = (state.tail + 1) % state.queue_size;
        state.count += 1;
        state.cond.signal(io);
    }

    pub fn pending(self: *ThreadPool) u32 {
        const state = self.state;
        state.mutex.lockUncancelable(io);
        defer state.mutex.unlock(io);
        return state.count;
    }
};
