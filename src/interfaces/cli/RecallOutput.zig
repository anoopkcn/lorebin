const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const List = @import("List.zig");
const terminal = @import("terminal.zig");
const Suggestion = lorebin.storage.Suggestion;

pub fn recall(result: lorebin.search.recall.Result, arena: mem.Allocator, list: *List) !void {
    const w = list.term.writer;
    for (result.attention) |item| try notice(item, arena, list);
    if (result.coverage) |coverage| {
        for (coverage.skipped) |skip| try list.warningField("Skipped", try arena.print("{s} ({t})", .{ skip.project, skip.reason }), null);
        for (coverage.corrections) |fix| try list.field("Spelling", try arena.print("{s} in {s} -> {s}", .{ fix.spelling.from, fix.project, fix.spelling.to }));
    }
    if (result.correction) |fix| try list.correction(fix);
    if (result.empty_store) return w.writeAll(if (result.coverage == null) "No recorded engineering memory in this checkout.\n" else "No recorded engineering memory in the searched projects.\n");
    if (result.matches.len == 0 and result.omitted == 0) return w.writeAll("No relevant engineering memory found.\n");
    if (result.unmatched.len != 0)
        try terminal.line(list.term, .dim, "Unmatched words: {s}", .{try List.unmatchedWords(arena, result.unmatched)});
    if (result.weak) try list.weak();
    list.spaced = true;
    list.shared_paths = result.coverage == null and result.matches.len > 1;
    var all_unverified = true;
    for (result.matches) |match| {
        if (match.record.conflicts_with != null or match.superseded_by.len != 0) list.shared_paths = false;
        if (match.check.status != .unverified) all_unverified = false;
    }
    const shared_verification = list.shared_paths and all_unverified and result.leads.len == 0;
    for (result.matches) |match| {
        const record = match.record;
        try list.details(arena, record, match);
        if (match.project) |p| {
            try list.idField(if (p.local) "Local" else "Outside lead", try arena.print("{s}/{s}", .{ p.id, record.id }));
            if (!p.local) try list.field("Checkout", p.root);
        }
        try list.replacements(match.superseded_by);
        try list.passages(record, match.passages, match.omitted_context);
        if (!shared_verification) try list.assessment(arena, match.check);
        try list.links(arena, match.sources.links);
        if (!list.shared_paths) try list.field("Path", try arena.print("{s}:{d}", .{ record.path, match.passages[0].line }));
    }
    for (result.linked) |match| try linked(match, arena, list);
    try textLeads(result.leads, arena, list, false);
    if (list.shared_paths) try list.pathTemplate();
    if (shared_verification) try list.field("Verification", "All results unverified");
    try list.omitted(result.omitted, .record, true);
}

pub fn textLeads(leads: []const lorebin.search.recall.Lead, arena: mem.Allocator, list: *List, brief: bool) !void {
    for (leads) |lead| {
        if (brief) {
            try list.item(lead.record.id, @tagName(lead.record.type), null, null);
        } else try list.record(lead.record);
        try list.field("Text lead", try arena.print("Words from {s} ({s})", .{ lead.seed, try mem.join(arena, ", ", lead.terms) }));
        if (lead.passage) |p| try list.passages(lead.record, &.{p}, false);
    }
}

fn linked(match: lorebin.search.linked.Match, arena: mem.Allocator, list: *List) !void {
    try list.record(match.record);
    try list.field("Via", try match.via.describe(arena));
    try list.replacements(match.superseded_by);
    if (match.summary) |text| try list.field("Summary", text);
}

pub fn similar(m: lorebin.search.similar.Match, arena: mem.Allocator, list: *List) !void {
    const h = m.best;
    const multiple = m.revisions.items.len > 1;
    if (h.suggestion) |s| {
        try list.suggestion(s.*, .inbox, .brief, try Suggestion.formatSender(arena, s.state.sender, s.sender_name));
    } else if (multiple) {
        try list.header(h.id, try arena.print("{d} revisions", .{m.revisions.items.len}), .yellow, h.title, null);
    } else {
        try list.recordTitle(h.id, h.type, h.status, h.title, null);
    }
    try list.idField("Project", m.project.id);
    if (h.suggestion != null) return list.field("Matched", try mem.join(arena, ", ", h.reasons));
    for (m.revisions.items, 0..) |rev, i| {
        const item = rev.hit;
        if (multiple) {
            const hash = item.revision.?;
            try list.idField("Revision", try arena.print("{s} ({t})", .{ hash[0..@min(12, hash.len)], item.type }));
            if (i != 0) try list.titleField(item.title);
        }
        if (item.status) |status| {
            if (multiple or item.type != .task) try list.statusField(status);
        }
        if (item.reasons.len != 0) {
            try list.field("Matched", try mem.join(arena, ", ", item.reasons));
        } else try list.field("Related", "Same record ID in another checkout");
        for (rev.locations.items) |loc| {
            const label = if (loc.branch) |branch| try arena.print("{s} ({s})", .{ loc.root, branch }) else loc.root;
            try list.field("Checkout", label);
        }
    }
}

pub fn notice(n: lorebin.search.attention.Notice, arena: std.mem.Allocator, list: *List) !void {
    try list.field("Check", try arena.print("{s}  {s} · {s} · {s} · {s}", .{ n.id, n.title, n.action, n.reason, n.action_id }));
}
