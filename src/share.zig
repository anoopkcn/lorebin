const State = @import("State.zig");
const Project = @import("Project.zig");
const api = @import("coordination.zig");

pub fn checkAccess(p: Project) anyerror!void {
    if (p.meta.statFile(p.io, "state/pending", .{ .follow_symlinks = false })) |_| {
        const s = try State.open(p);
        defer s.close();
        try api.recover(s, null);
    } else |err| if (err != error.FileNotFound) return err;
}
