const std = @import("std");

test {
    _ = @import("version_test.zig");
    _ = @import("buffer_test.zig");
    _ = @import("misc_test.zig");
    _ = @import("fsm_test.zig");
    _ = @import("lifo_test.zig");
    _ = @import("fix_ring_buffer_test.zig");
    _ = @import("simple_ring_buffer_test.zig");
    _ = @import("var_ring_buffer_test.zig");
    _ = @import("list_test.zig");
    _ = @import("hash_test.zig");
    _ = @import("mem_pool_test.zig");
    _ = @import("ipc_test.zig");
    _ = @import("notify_test.zig");
    _ = @import("poller_test.zig");
    _ = @import("thread_pool_test.zig");
    _ = @import("wheel_timer_test.zig");
    _ = @import("log_test.zig");
    _ = @import("obj_arc_test.zig");
}
