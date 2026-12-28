//! Shared building blocks used by the CN, RAN and UE subsystems.

const std = @import("std");

pub const component = @import("component.zig");
pub const lifecycle = @import("lifecycle.zig");
pub const message = @import("message.zig");
pub const thread = @import("thread.zig");
pub const types = @import("types.zig");
pub const fapi = @import("fapi.zig");

test {
    std.testing.refAllDecls(@This());
}
