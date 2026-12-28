const std = @import("std");

pub fn hashUint32(value: u32) u32 {
    return value;
}

pub fn equalUint32(a: u32, b: u32) bool {
    return a == b;
}

pub fn hashString(text: []const u8) u32 {
    var result: u32 = 5381;
    for (text) |c| {
        result = (result << 5) +% result +% c;
    }
    return result;
}

pub fn equalString(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}
