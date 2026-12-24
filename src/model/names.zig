const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const Str = []const u8;

pub fn oneEdit(a: Str, b: Str) bool {
    if (a.len > b.len) return oneEdit(b, a);
    if (b.len - a.len > 1) return false;
    var i: usize = 0;
    while (i < a.len and ascii.toLower(a[i]) == ascii.toLower(b[i])) i += 1;
    if (a.len != b.len) return ascii.eqlIgnoreCase(a[i..], b[i + 1 ..]);
    if (i == a.len) return false;
    if (ascii.eqlIgnoreCase(a[i + 1 ..], b[i + 1 ..])) return true;
    return i + 1 < a.len and ascii.toLower(a[i]) == ascii.toLower(b[i + 1]) and
        ascii.toLower(a[i + 1]) == ascii.toLower(b[i]) and ascii.eqlIgnoreCase(a[i + 2 ..], b[i + 2 ..]);
}

pub fn near(a: Str, b: Str) bool {
    if (mem.eql(u8, a, b)) return false;
    var i: usize = 0;
    for (a) |c| if (ascii.isDigit(c)) {
        while (i < b.len and !ascii.isDigit(b[i])) i += 1;
        if (i == b.len or b[i] != c) return false;
        i += 1;
    };
    for (b[i..]) |c| if (ascii.isDigit(c)) return false;
    return ascii.eqlIgnoreCase(a, b) or oneEdit(a, b);
}
