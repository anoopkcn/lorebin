const std = @import("std");
const lorebin = @import("lorebin");
const Doctor = lorebin.storage.Doctor;
const Output = @import("Output.zig");
const terminal = @import("terminal.zig");
const arguments = @import("arguments.zig");
const context = @import("context.zig");
const Str = []const u8;

pub fn run(args: *arguments.Args, refs: *lorebin.storage.Registry.References, out: Output) !void {
    const arena = refs.local.arena;
    const all = args.remove("--all") != null;
    var options = try context.comparisonOptions(arena, args);
    options.since = try args.once("--since");
    const limit = try args.limit();
    if (args.values.items.len != 0) return arguments.invalid("Remove {s} from 'doctor'. Run 'lorebin doctor --help' for available checks.", .{args.values.items[0]});
    const report = try Doctor.diagnose(refs, options, limit);
    if (out.json) try out.result(report) else try print(arena, out, report, all);
    if (report.counts.fix != 0) return error.DoctorProblems;
}

fn print(arena: std.mem.Allocator, out: Output, report: Doctor.Report, all: bool) !void {
    const writer = out.term.writer;
    if (out.quiet) {
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        for (report.findings) |finding| for (finding.records) |id| {
            if (!(try seen.getOrPut(arena, id)).found_existing) try out.printId(id);
        };
        return;
    }
    const counts = report.counts;
    try writer.print("{d} {s} checked   Fix {d}   Review {d}   Improve {d}\n", .{ report.checked, if (report.checked == 1) "memory" else "memories", counts.fix, counts.review, counts.improve });
    if (report.checks_deferred) {
        try writer.writeAll("Fix the unreadable records and rerun doctor to check links, evidence and merges.\n");
    } else switch (report.merge) {
        .current => if (all) try writer.writeAll("Checked the current checkout only.\n"),
        .pending => try writer.writeAll("Compared the pending merge with both branches.\n"),
        .committed => try writer.writeAll("Compared the latest merge with both parents.\n"),
        .unavailable => try terminal.line(out.term, .yellow, "Merge comparison incomplete. Check the original branches.", .{}),
    }
    var remaining = report.findings;
    var omitted = report.omitted;
    for (std.enums.values(Doctor.Level)) |level| {
        const n = @min(remaining.len, counts.get(level));
        if (n == 0) continue;
        const section = remaining[0..n];
        remaining = remaining[n..];
        const color: std.Io.Terminal.Color = switch (level) {
            .fix => .red,
            .review => .yellow,
            .improve => .cyan,
        };
        try writer.writeByte('\n');
        try terminal.line(out.term, color, "{s}", .{switch (level) {
            .fix => "Fix",
            .review => "Review",
            .improve => "Improve",
        }});
        if (all or level != .improve) {
            const shown = if (!all and level == .review) @min(10, n) else n;
            for (section[0..shown]) |finding| try display(arena, out, finding, all);
            omitted += n - shown;
            continue;
        }
        var groups: std.EnumArray(Doctor.Kind, usize) = .initFill(0);
        for (section) |finding| groups.getPtr(finding.kind).* += 1;
        for (std.enums.values(Doctor.Kind)) |kind| {
            const count = groups.get(kind);
            if (count == 0) continue;
            const label: Str = switch (kind) {
                .missing_evidence => "Missing evidence",
                .untested_fact => "Facts without recorded tests",
                .missing_rationale => "Rules without a rationale",
                .missing_result => "Test tasks without a result note",
                .unknown_field => "Unrecognized fields",
                else => unreachable,
            };
            try writer.print("  {s}  {d}\n", .{ label, count });
        }
    }
    if (omitted != 0) try writer.print("\n{d} more findings.\n", .{omitted});
    if (omitted != 0 or (!all and counts.improve != 0)) try writer.writeAll("Run 'lorebin doctor --all' for details.\n");
}

fn display(arena: std.mem.Allocator, out: Output, f: Doctor.Finding, all: bool) !void {
    const w = out.term.writer;
    if (f.level == .fix) {
        const reason = if (f.target) |target| try arena.print("{s} {s}", .{ f.reason, target }) else f.reason;
        try out.location(try arguments.displayPath(arena, f.path), f.line, .red, reason);
    } else if (f.check) |check| {
        var list = out.list();
        try list.header(check.id, "stale", .yellow, check.title, null);
        try list.field("Last check", check.at orelse check.verified orelse "Not recorded");
        if (all) {
            for (check.changed) |c| try list.warningField("Recheck", try c.describe(arena), null);
            for (check.unknown) |c| try list.field("Unknown", try c.describe(arena));
        } else try list.warningField("Recheck", f.reason, null);
    } else {
        try w.print("  {s}\n", .{f.reason});
    }
    if (f.context.len != 0) {
        try w.writeAll("  Example context");
        for (f.context) |c| try w.print("  {s}={s}", .{ c.name, c.value });
        try w.writeByte('\n');
    }
    if (f.check == null and (all or f.level == .review or f.kind == .rule_conflict)) {
        const n = if (all) f.evidence.len else @min(3, f.evidence.len);
        for (f.evidence[0..n]) |entry| {
            try w.print("  {s}  {s}", .{ entry.id, entry.title });
            if (all) if (entry.subject) |subject| try w.print("  {s}", .{subject});
            if (all) for (entry.conditions) |condition| try w.print("  {s}={s}", .{ condition.name, condition.value });
            if (entry.run) |run_info| {
                try w.print("  {s}  {s}", .{ run_info.producer, run_info.run });
                if (run_info.event) |event| try w.print("  {s}", .{event});
            }
            if (!entry.data.empty()) try w.print("  {s}", .{entry.data.bytes});
            try w.writeByte('\n');
            if (all) for (entry.assessments) |row| {
                try w.print("    {s}  {t}  {t}", .{ row.reviewer, row.judgment, row.standing });
                if (row.applicability) |scope| try w.print("  {t}", .{scope});
                try w.print("  {s}\n", .{row.note});
            };
        }
        if (n < f.evidence.len) try w.print("  and {d} more records\n", .{f.evidence.len - n});
    }
    for (f.investigations) |task| try w.print("  Open task  {s}  {s}\n", .{ task.id, task.title });
    if (all or f.level == .review) try w.print("  {s}\n", .{f.action});
}
