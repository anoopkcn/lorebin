const lorebin = @import("lorebin");
const Output = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const terminal = @import("terminal.zig");
const List = @import("List.zig");
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const help = @import("help.zig");
const Str = []const u8;

columns: usize = 0,
term: Io.Terminal,
tty: bool,
json: bool,
quiet: bool = false,

pub fn init(io: Io, env: *const std.process.Environ.Map, writer: *Io.Writer, json: bool) !Output {
    terminal.color_allowed = !json and !env.contains("NO_COLOR") and
        !mem.eql(u8, env.get("TERM") orelse "", "dumb");
    const stdout = Io.File.stdout();
    const tty = !json and try stdout.isTty(io);
    var color = tty and terminal.color_allowed;
    if (color and @import("builtin").os.tag == .windows) stdout.enableAnsiEscapeCodes(io) catch {
        color = false;
    };
    return .{
        .term = .{ .writer = writer, .mode = if (color) .escape_codes else .no_color },
        .tty = tty,
        .columns = if (tty) terminalWidth(io) catch 0 else 0,
        .json = json,
    };
}

fn terminalWidth(io: Io) !usize {
    const file = Io.File.stdout();
    if (@import("builtin").os.tag == .windows) {
        var info = std.os.windows.CONSOLE.USER_IO.GET_SCREEN_BUFFER_INFO;
        if (try info.operate(io, file) != .SUCCESS) return 0;
        return @intCast(@max(0, info.Data.dwWindowSize.X));
    }
    var size: std.posix.winsize = std.mem.zeroes(std.posix.winsize);
    const op = try io.operate(.{ .device_io_control = .{
        .file = file,
        .code = std.posix.T.IOCGWINSZ,
        .arg = &size,
    } });
    return if (op.device_io_control < 0) 0 else size.col;
}

pub fn writeJson(out: Output, value: anytype) !void {
    try std.json.Stringify.value(value, .{}, out.term.writer);
    try out.term.writer.writeByte('\n');
}

pub fn result(out: Output, value: anytype) !void {
    try out.writeJson(.{ .version = 1, .result = value });
}

pub fn helpPage(out: Output, value: Str) !void {
    if (out.json) return out.result(value);
    return help.write(out.term, value);
}

pub fn saved(out: Output, summary: anytype) !void {
    if (out.json) return out.result(summary);
    try out.printId(summary.id);
}

pub fn list(out: Output) List {
    return .{ .term = out.term, .columns = out.columns };
}

pub fn render(out: Output, arena: mem.Allocator, data: anytype) !void {
    if (out.json) return out.result(data);
    var rows = out.list();
    return data.print(arena, &rows);
}

pub fn location(out: Output, path: Str, line: usize, color: ?Io.Terminal.Color, text: Str) !void {
    try terminal.write(out.term, .bold, path);
    try out.term.writer.print(":{d}: ", .{line});
    try terminal.write(out.term, color, text);
    try out.term.writer.writeByte('\n');
}

pub fn printId(out: Output, key: Str) !void {
    try out.term.writer.print("{s}\n", .{key});
}

pub fn titleMatch(out: Output, project: ?Str, id: Str, title: Str) !void {
    var buf: [Project.qualified_len]u8 = undefined;
    const key = if (project) |p| try std.fmt.bufPrint(&buf, "{s}/{s}", .{ p, id }) else id;
    try terminal.idAndTitle(out.term, key, title);
}

pub fn projectInfo(out: Output, project: Project, registry: ?Registry) !void {
    const parent = try project.readProjectId("forked-from");
    const slug = if (registry != null and project.id != null)
        (try registry.?.slugs()).forCheckout(project.id.?, project.path)
    else
        null;
    if (out.json) return out.result(.{ .id = project.id, .slug = slug, .path = project.path, .forked_from = parent });
    var rows = out.list();
    try rows.item(project.id orelse "No project ID", "project", null, null);
    try rows.field("Path", project.path);
    if (slug) |name| try rows.idField("Slug", name);
    if (parent) |id| try rows.idField("Forked from", id);
}

test "title view styles full local and qualified IDs without wrapping the titles" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    const out: Output = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .tty = true, .json = false };
    try out.titleMatch(null, "gtkhc87kpdgg", "Collect versions");
    const title = "Investigate how to connect several projects across multiple checkouts";
    try out.titleMatch("p-h905zp1km64f8d3w", "k7mx4p9q2v8d", title);
    try std.testing.expectEqualStrings(
        "\x1b[36mgtkhc87kpdgg\x1b[0m  \x1b[1mCollect versions\x1b[0m\n" ++
            "\x1b[36mp-h905zp1km64f8d3w/k7mx4p9q2v8d\x1b[0m  \x1b[1m" ++ title ++ "\x1b[0m\n",
        w.buffered(),
    );
}
