const std = @import("std");
const Resolution = @import("../engine/Resolution.zig");
const Candidate = Resolution.Candidate;
const Record = @import("../model/Record.zig");
const Catalog = @import("../storage/Catalog.zig");
const model = Record.model;

pub fn select(catalog: Catalog, rules: Resolution, conditions: []const model.Condition, limit: usize) ![]const Candidate {
    const arena = catalog.arena;
    const capacity = @min(limit, catalog.records.count());
    var selected: std.StringArrayHashMapUnmanaged(Candidate) = .empty;
    try selected.ensureTotalCapacity(arena, capacity);
    for (rules.candidates.values()) |candidate| {
        if (selected.count() == capacity) return selected.values();
        if (candidate.relevant(rules.outcome)) selected.putAssumeCapacityNoClobber(candidate.record.summary.id, candidate);
    }
    if (rules.outcome == .resolved) {
        var start: usize = 0;
        for (0..2) |_| {
            const end = selected.count();
            for (start..end) |i| {
                for (selected.values()[i].record.links) |link| {
                    if (selected.count() == capacity) return selected.values();
                    if (!link.kind.isBasis() or selected.contains(link.target)) continue;
                    const source = catalog.records.get(link.target) orelse continue;
                    if (link.properties.revision) |rev| if (!std.mem.eql(u8, rev, source.summary.revision)) continue;
                    if (!Record.isEvidence(source.summary.type)) continue;
                    const candidate = rules.candidates.get(link.target) orelse Candidate.assess(source, rules.history, conditions);
                    if (candidate.lifecycle == .current and candidate.applicability == .matches)
                        selected.putAssumeCapacityNoClobber(link.target, candidate);
                }
            }
            start = end;
        }
    }
    for ([_]model.Applicability{ .matches, .unknown, .changed }) |state| {
        for ([_]bool{ true, false }) |current| {
            for (catalog.records.values()) |record| {
                if (selected.count() == capacity) return selected.values();
                const id = record.summary.id;
                if (selected.contains(id)) continue;
                const candidate = rules.candidates.get(id) orelse Candidate.assess(record, rules.history, conditions);
                if (candidate.applicability != state or (candidate.lifecycle == .current) != current) continue;
                selected.putAssumeCapacityNoClobber(id, candidate);
            }
        }
    }
    return selected.values();
}
