const min_cached = 256;
const max_tasks = 4;
const records_per_task = 64;

fn taskCount(count: usize) usize {
    return @min(max_tasks, @max(1, (count + records_per_task - 1) / records_per_task));
}
