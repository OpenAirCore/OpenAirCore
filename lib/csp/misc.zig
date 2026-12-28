const std = @import("std");

pub const version = @import("version.zig");
pub const buffer = @import("buffer.zig");

/// Returns true when `n` is a non-zero power of two.
pub fn isPower2(n: u32) bool {
    return n != 0 and (n & (n - 1)) == 0;
}

/// Rounds `n` up to a multiple of `align_size`.
pub fn calcAlignSize(n: u32, align_size: u32) u32 {
    return (n + (align_size - 1)) & (~(align_size - 1));
}

/// Rounds `n` up to a multiple of `align_size` using 64-bit arithmetic.
pub fn calcAlignSize64(n: u64, align_size: u64) u64 {
    return (n + (align_size - 1)) & (~(align_size - 1));
}

/// Returns the smallest power of two greater than or equal to `n`.
pub fn nextPowerOfTwo(n: u64) u64 {
    if (n <= 1) return 1;
    var v: u64 = 1;
    while (v < n) : (v <<= 1) {}
    return v;
}

var fence_atomic = std.atomic.Value(u8).init(0);

/// Issues a sequentially consistent atomic fence.
pub inline fn atomicFence() void {
    _ = fence_atomic.fetchAdd(0, .seq_cst);
}

/// Returns the parent object containing the given member pointer.
pub fn containerOf(comptime T: type, ptr: anytype, comptime member: []const u8) *T {
    const parent_addr = @intFromPtr(ptr) - @offsetOf(T, member);
    return @ptrFromInt(parent_addr);
}

const bin_hex_table = "0123456789abcdef";

/// Convert binary data into lowercase hex text, 16 bytes per line.
/// Returns the number of characters written (excluding the terminating NUL).
pub fn bin2Hex(src: []const u8, dst: []u8) i32 {
    if (dst.len < 3) return 0;

    const full_size = src.len * 3 + 3;
    var out_char_num: usize = src.len;
    var term_char: u8 = '.';
    if (dst.len < full_size) {
        out_char_num = (dst.len - 3) / 3;
        term_char = '!';
    }

    var i: usize = 0;
    while (i < out_char_num) : (i += 1) {
        const value = src[i];
        const idx = i * 3;
        dst[idx] = bin_hex_table[value >> 4];
        dst[idx + 1] = bin_hex_table[value & 0x0f];
        dst[idx + 2] = if (15 == i % 16) '\n' else ' ';
    }

    const end = out_char_num * 3;
    dst[end] = term_char;
    dst[end + 1] = '\n';
    dst[end + 2] = 0;
    return @intCast(end + 2);
}

inline fn fastLog2UintShift(x: *u64, comptime k: u32, v: *u32) void {
    if (x.* >= (@as(u64, 1) << k)) {
        v.* += k;
        x.* >>= k;
    }
}

pub fn fastLog2Uint(n: u64) u32 {
    var x = n;
    var v: u32 = 0;
    fastLog2UintShift(&x, 32, &v);
    fastLog2UintShift(&x, 16, &v);
    fastLog2UintShift(&x, 8, &v);
    fastLog2UintShift(&x, 4, &v);
    fastLog2UintShift(&x, 2, &v);
    fastLog2UintShift(&x, 1, &v);
    return v;
}

pub fn fastLog2Uint1(n: u64) u32 {
    var x = n;
    var v: u32 = 0;
    if (x >= (@as(u64, 1) << 32)) {
        v += 32;
        x >>= 32;
    }
    if (x >= (@as(u64, 1) << 16)) {
        v += 16;
        x >>= 16;
    }
    if (x >= (@as(u64, 1) << 8)) {
        v += 8;
        x >>= 8;
    }
    if (x >= (@as(u64, 1) << 4)) {
        v += 4;
        x >>= 4;
    }
    if (x >= (@as(u64, 1) << 2)) {
        v += 2;
        x >>= 2;
    }
    if (x >= (@as(u64, 1) << 1)) {
        v += 1;
        x >>= 1;
    }
    return v;
}

pub fn fastLog10Uint(n: u64) u32 {
    var x = n;
    var v: u32 = 0;
    if (x >= 10_000_000_000_000_000) {
        v += 16;
        x /= 10_000_000_000_000_000;
    }
    if (x >= 100_000_000) {
        v += 8;
        x /= 100_000_000;
    }
    if (x >= 10_000) {
        v += 4;
        x /= 10_000;
    }
    if (x >= 100) {
        v += 2;
        x /= 100;
    }
    if (x >= 10) v += 1;
    return v;
}

const LOG2_FLOAT_TABLE_SIZE = 1024;
var log2_float_table: [LOG2_FLOAT_TABLE_SIZE]f64 = undefined;
var log2_float_table_ready: bool = false;

fn ensureLog2FloatTable() void {
    if (log2_float_table_ready) return;
    var i: usize = 0;
    while (i < LOG2_FLOAT_TABLE_SIZE) : (i += 1) {
        log2_float_table[i] = @log2(1.0 + @as(f64, @floatFromInt(i)) / LOG2_FLOAT_TABLE_SIZE);
    }
    log2_float_table_ready = true;
}

pub fn fastLog2Float(x: f64) f64 {
    ensureLog2FloatTable();
    const bits: i64 = @bitCast(x);
    const exponent: i32 = @intCast((bits >> 52) - 0x3ff);
    const mantissa: usize = @intCast((bits >> (52 - 10)) & (LOG2_FLOAT_TABLE_SIZE - 1));
    return @as(f64, @floatFromInt(exponent)) + log2_float_table[mantissa];
}

pub fn fastLog10Float(x: f64) f64 {
    return 0.301029996 * fastLog2Float(x);
}

pub fn convToPow2(n: u64) u64 {
    if (n > (@as(u64, 1) << 63)) return 0;
    var i: u64 = 1;
    while (i < n) : (i <<= 1) {}
    return i;
}

pub fn milliTimestamp() i64 {
    return std.Io.Clock.awake.now(std.Options.debug_io).toMilliseconds();
}

pub fn microTimestamp() i64 {
    return std.Io.Clock.awake.now(std.Options.debug_io).toMicroseconds();
}

pub fn nanoTimestamp() i64 {
    return std.Io.Clock.awake.now(std.Options.debug_io).toNanoseconds();
}

pub fn since(t: i64) i64 {
    return milliTimestamp() - t;
}

pub fn sleepUs(usec: u64) void {
    if (usec == 0) return;
    const duration = std.Io.Duration.fromNanoseconds(@intCast(@as(u128, usec) * std.time.ns_per_us));
    std.Io.sleep(std.Options.debug_io, duration, .awake) catch {};
}

pub fn delayStrictUs(timestamp: *u64, delay_us: u64) void {
    const now: u64 = @intCast(@max(microTimestamp(), 0));
    const elapsed = now -% timestamp.*;
    const delay_tick: u64 = if (elapsed > delay_us) 0 else delay_us - elapsed;
    timestamp.* = now;
    if (delay_tick > 0) sleepUs(delay_tick);
}

pub fn arrivalDelayTimeUs(last_timestamp: *u64, delay_us: u64) bool {
    const now: u64 = @intCast(@max(microTimestamp(), 0));
    if (now -% last_timestamp.* >= delay_us) {
        last_timestamp.* = now;
        return true;
    }
    return false;
}

const month_names = "JanFebMarAprMayJunJulAugSepOctNovDec";

pub const DateTime = struct {
    year: i32 = 0,
    month: i32 = 1,
    day: i32 = 1,
    hour: i32 = 0,
    minute: i32 = 0,
    second: i32 = 0,
};

fn parseTwoDigits(text: []const u8, idx: usize) ?i32 {
    if (idx + 2 > text.len) return null;
    const a = text[idx];
    const b = text[idx + 1];
    if (a < '0' or a > '9' or b < '0' or b > '9') return null;
    return @as(i32, a - '0') * 10 + @as(i32, b - '0');
}

pub fn compileDateTime(date: ?[]const u8, time: ?[]const u8) DateTime {
    var result = DateTime{};
    const d = date orelse return result;
    const t = time orelse return result;

    var it = std.mem.tokenizeScalar(u8, d, ' ');
    const month_str = it.next() orelse return result;
    const day_str = it.next() orelse return result;
    const year_str = it.next() orelse return result;

    const day = std.fmt.parseInt(i32, day_str, 10) catch return result;
    const year = std.fmt.parseInt(i32, year_str, 10) catch return result;
    result.day = day;
    result.year = year;

    const prefix_len = @min(month_str.len, 3);
    if (month_str.len >= 3) {
        var m: usize = 0;
        while (m < 12) : (m += 1) {
            if (std.mem.eql(u8, month_str[0..prefix_len], month_names[m * 3 .. m * 3 + 3])) {
                result.month = @intCast(m + 1);
                break;
            }
        }
    }

    if (t.len >= 8) {
        if (parseTwoDigits(t, 0)) |h| result.hour = h;
        if (parseTwoDigits(t, 3)) |mi| result.minute = mi;
        if (parseTwoDigits(t, 6)) |s| result.second = s;
    }
    return result;
}

pub fn compileDateTimeStr(buf: []u8, date: ?[]const u8, time: ?[]const u8) []const u8 {
    const dt = compileDateTime(date, time);
    return std.fmt.bufPrint(buf, "{d}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}", .{
        dt.year,
        @as(u32, @intCast(@max(dt.month, 0))),
        @as(u32, @intCast(@max(dt.day, 0))),
        @as(u32, @intCast(@max(dt.hour, 0))),
        @as(u32, @intCast(@max(dt.minute, 0))),
        @as(u32, @intCast(@max(dt.second, 0))),
    }) catch "";
}
