const lorebin = @import("lorebin");
const Session = @import("Session.zig");
const std = @import("std");
const mem = std.mem;
const terminal = @import("terminal.zig");
const diagnostic = terminal.diagnostic;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Suggestion = lorebin.storage.Suggestion;
const Str = []const u8;

pub const Item = union(enum) { record: Str, suggestion: Suggestion };

pub fn resolveItem(project: Project, registry: ?Registry, target: Project.Reference) !Item {
    const ref = target.ref;
    if (target.project) |id| {
        if (!mem.eql(u8, project.id orelse "", id)) return error.ExternalEdit;
        return .{ .record = try project.resolve(ref) };
    }
    const id = project.resolve(ref) catch |err| if (err == error.MissingRecord) null else return err;
    const suggestion = if (!Project.isId(ref) and registry != null and project.id != null)
        Suggestion.get(registry.?, project.id.?, null, ref) catch |err| if (err == error.NoSuggestion) null else return err
    else
        null;
    if (suggestion) |item| {
        if (id == null) return .{ .suggestion = item };
        diagnostic(.red, "Multiple items match '{s}'. Use the full ID or PROJECT/ID for a record.", .{ref});
        return error.Ambiguous;
    }
    return .{ .record = id orelse return error.MissingItem };
}

pub fn sessionItemId(c: Session, ref: Str, partial: bool) !?Str {
    const draft = mem.startsWith(u8, ref, "d-");
    if (!draft and !try c.shared()) return null;
    if (!partial) return ref;
    const id = if (draft) try c.draftId(ref) orelse return null else ref;
    const p = c.state.project;
    const reg = Registry.openLocal(c.init, p);
    defer if (reg) |registry| registry.close();
    if (resolveItem(p, reg, .{ .ref = ref })) |_| {
        if (!draft) return null;
        diagnostic(.red, "Multiple items match '{s}'. Use the full ID.", .{ref});
        return error.Ambiguous;
    } else |err| if (err != error.MissingItem) return err;
    return id;
}
