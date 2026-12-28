const std = @import("std");
const testing = std.testing;
const misc = @import("misc.zig");

test "cmn base" {
    try testing.expect(misc.isPower2(1));
    try testing.expect(misc.isPower2(1024));
    try testing.expect(!misc.isPower2(0));
    try testing.expect(!misc.isPower2(1023));
    try testing.expectEqual(@as(u32, 16), misc.calcAlignSize(8, 16));
    try testing.expectEqual(@as(u32, 64), misc.calcAlignSize(64, 64));
    try testing.expectEqual(@as(u32, 128), misc.calcAlignSize(65, 64));
    misc.atomicFence();
}

test "bin2Hex" {
    const src = [_]u8{ 0x00, 0x0f, 0x10, 0xff, 'A' };
    var dst: [200]u8 = undefined;
    const n = misc.bin2Hex(&src, &dst);
    try testing.expectEqual(@as(i32, @intCast(src.len * 3 + 2)), n);
    try testing.expectEqualStrings("00 0f 10 ff 41 .\n", dst[0..@intCast(n)]);
}

test "fast log helpers" {
    try testing.expectEqual(@as(u32, 0), misc.fastLog2Uint(0));
    try testing.expectEqual(@as(u32, 63), misc.fastLog2Uint(std.math.maxInt(u64)));
    try testing.expectEqual(@as(u32, 63), misc.fastLog2Uint1(std.math.maxInt(u64)));
    var i: u64 = 1;
    while (i < 100000) : (i += 1) {
        const v1 = misc.fastLog2Uint(i);
        const v2 = misc.fastLog2Uint1(i);
        try testing.expectEqual(v1, v2);
    }
    try testing.expectEqual(@as(u32, 19), misc.fastLog10Uint(std.math.maxInt(u64)));
    try testing.expectEqual(@as(u32, 3), misc.fastLog10Uint(1000));
    try testing.expectApproxEqAbs(@as(f64, 10.0), misc.fastLog2Float(1024.0), 0.001);
    try testing.expectApproxEqAbs(@as(f64, 3.0), misc.fastLog10Float(1000.0), 0.001);
}

test "time and convPow2" {
    const t0 = misc.microTimestamp();
    misc.sleepUs(1000);
    const t1 = misc.microTimestamp();
    try testing.expect(t1 >= t0 + 500);
    try testing.expect(misc.milliTimestamp() > 0);
    try testing.expect(misc.since(misc.milliTimestamp()) <= 1);
    try testing.expectEqual(@as(u64, 1), misc.convToPow2(0));
    try testing.expectEqual(@as(u64, 1024), misc.convToPow2(1000));
    try testing.expectEqual(@as(u64, 0), misc.convToPow2((@as(u64, 1) << 63) + 1));

    var ts: u64 = 0;
    misc.delayStrictUs(&ts, 0);
    try testing.expect(ts > 0);
    var last: u64 = 0;
    try testing.expect(misc.arrivalDelayTimeUs(&last, 0));
    try testing.expect(!misc.arrivalDelayTimeUs(&last, 1_000_000));
}

test "date time parser" {
    const dt = misc.compileDateTime("Dec 5 2026", "01:02:03");
    try testing.expectEqual(@as(i32, 2026), dt.year);
    try testing.expectEqual(@as(i32, 12), dt.month);
    try testing.expectEqual(@as(i32, 5), dt.day);
    try testing.expectEqual(@as(i32, 1), dt.hour);
    try testing.expectEqual(@as(i32, 2), dt.minute);
    try testing.expectEqual(@as(i32, 3), dt.second);

    var buf: [64]u8 = undefined;
    try testing.expectEqualStrings("2026-12-05 01:02:03", misc.compileDateTimeStr(&buf, "Dec 5 2026", "01:02:03"));
}
