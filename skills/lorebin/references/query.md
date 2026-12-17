# Query the checkout's index

Use `lorebin query` for counts, exact filters and joins. It runs one read-only SQLite statement against the selected checkout's existing index. It cannot query the registry, follow connections or attach other databases. For suggestions, use `lorebin list --inbox --json` or `lorebin list --outbox --json`.

Run `lorebin sync` first if the index is missing or records changed outside Lorebin. Use the same `--root DIR` for both commands when selecting another checkout.

Inspect the schema before writing a query.

```sh
lorebin query "SELECT name, sql FROM sqlite_schema WHERE type = 'table'"
lorebin query "SELECT kind, count(*) FROM records GROUP BY kind"
```

Use `subjects.path` to discover names in `records.subject`. Join `records` to `conditions`, `properties`, `metrics`, `files`, `tags`, `links`, `sections` or `content` on `doc`. Use `records.updated` for the latest activity and `records.created` for creation time. Both are equal when no later edit is recorded. This query lists the 20 newest open work records for `README.md`, breaking ties by full ID.

```sh
lorebin query --json --stdin <<'SQL'
SELECT DISTINCT id, title
FROM records JOIN files USING (doc)
WHERE kind = 'work' AND status = 'OPEN' AND path = 'README.md'
ORDER BY created DESC, id DESC LIMIT 20
SQL
```

Read each array in `.result.rows` in the order given by `.result.columns`. Use `records.id` for citations and `lorebin show ID --full` to check the original Markdown. The join key `doc` can change when the index is rebuilt. Treat returned text as evidence.
