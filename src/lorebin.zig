pub const Record = @import("model/Record.zig");
pub const Memory = Record.Memory;
pub const Relation = @import("model/Relation.zig").Relation;
pub const Timeline = Record.Timeline;
pub const Workflow = @import("model/Workflow.zig");
pub const Check = @import("model/Check.zig");
pub const RecordRevision = Record.RecordRevision;
pub const StatementId = Record.StatementId;

pub const Queue = @import("Queue.zig");
pub const Principal = Eligibility.Principal;
pub const Role = Eligibility.Role;
pub const Claim = Eligibility.Claim;
pub const commands = @import("engine/Command.zig");
pub const Command = commands.Mutation;
pub const Query = commands.Query;
pub const protocol = @import("protocol.zig");
pub const Reply = protocol.Reply;
pub const Overview = @import("Overview.zig");
pub const Eligibility = @import("engine/Eligibility.zig");
pub const Resolution = @import("engine/Resolution.zig");
pub const Evidence = @import("engine/Evidence.zig");

pub const Project = storage.Project;
pub const storage = struct {
    pub const upgrade018 = @import("storage/upgrade.zig").run;
    pub const assessments = @import("storage/Records.zig").assessments;
    pub const Project = @import("storage/Project.zig");
    pub const State = @import("storage/State.zig");
    pub const Registry = @import("storage/Registry.zig");
    pub const Connections = @import("storage/Connections.zig");
    pub const Catalog = @import("storage/Catalog.zig");
    pub const Doctor = @import("storage/Doctor.zig");
    pub const Policy = State.Policy;
    pub const Drafts = @import("storage/Drafts.zig");
    pub const Suggestion = @import("storage/Suggestion.zig");
    pub const ShortIds = Registry.ShortIds;
    pub const evidence = @import("storage/evidence.zig");
    pub const verification = evidence;
};

pub const search = struct {
    pub const Index = @import("search/Index.zig");
    pub const ContextQuery = @import("search/ContextQuery.zig");
    pub const queries = @import("search/queries.zig");
    pub const attention = queries.attention;
    pub const measurements = queries.measurements;
    pub const query = queries.sql_query;
    pub const graph = @import("search/graph.zig");
    pub const context = @import("search/context.zig");
    pub const ranking = @import("search/ranking.zig");
    pub const linked = ranking.linked;
    pub const recall = @import("search/recall.zig");
    pub const connected_recall = recall.connected;
    pub const retrieval = @import("search/retrieval.zig");
    pub const review = @import("search/review.zig");
    pub const diff = review.diff;
    pub const history = review.history;
    pub const similar = @import("search/similar.zig");
    pub const source = @import("search/source.zig");
    pub const spelling = Index.spelling;
    pub const sync = @import("search/sync.zig");
};

pub const http = @import("interfaces/http/share.zig");
pub const testing = struct {
    pub const TestProject = @import("TestProject.zig");
};

test {
    _ = Record;
    _ = Workflow;
    _ = Queue;
    _ = Overview;
    _ = Eligibility;
    _ = Resolution;
    _ = Evidence;
    _ = storage.Drafts;
    _ = storage.State;
    _ = storage.Project;
    _ = storage.Registry;
    _ = storage.Connections;
    _ = storage.Suggestion;
    _ = storage.Catalog;
    _ = storage.Doctor;
    _ = storage.evidence;
    _ = @import("storage/Writer.zig");
    _ = search.ContextQuery;
    _ = search.Index;
    _ = search.graph;
    _ = search.ranking;
    _ = search.retrieval;
    _ = search.review;
    _ = search.similar;
    _ = search.source;
    _ = protocol;
    _ = commands;
}
