# Set values from real data

A guessed limit is a finding waiting to happen: too low and it breaks under real load, too high and it hides a problem or wastes money. So whenever a finding or a fix touches a value like these, measure first:

- Timeouts, retries, and backoff
- Memory and CPU limits, worker and pool sizes, concurrency
- Rate limits, batch and page sizes, queue and buffer sizes
- Scheduler, cron, and group timers, cache TTLs, polling intervals
- Alert thresholds and log or data retention

The same goes for any finding that depends on how the system really behaves, such as "this query will be slow", "this job could run out of memory", or "nobody uses this path".

## Find the sources

Look for these, in this order:

1. The `## Data sources` section of `.claude/audit.md`, if there is one. Use only what it lists, and ask nothing.
2. Connected MCP servers and CLIs for APM and error tracking, log search, cloud and container metrics, job and queue dashboards, and product analytics.
3. Read-only database access: a replica, a read-only role, or a read-only connection the project's docs describe.
4. The project's docs, infra config, and env files, for which of these it uses.

Run one cheap query against each to prove access works. Ask the user which ones may be queried, unless `.claude/audit.md` already lists them. With `--quick`, or when nobody can answer, use only the saved list.

## Measure

1. Query the real behavior over a window that includes peaks, ideally 30 days and never less than 7: p50, p95, p99, and max durations, peak memory per process, throughput, payload and row counts, and error and timeout rates. For a new code path with no history, use the closest existing one.
2. Pick the value from that data with stated headroom, such as "p99 is 41s and max is 58s, so the timeout is 90s". Fall back to a provider's documented limit only when it caps the value.
3. Cite the source, query, window, numbers, and the math in the finding or the fix. Aggregates only: never copy customer rows, emails, or other personal data into a report, ledger, or chat.

## Stay read-only

Production access is read-only, always. Use a replica or a read-only role when one exists, bound every query by time and add a `LIMIT`, and avoid queries that scan or lock large tables during busy hours. Never write, migrate, or change config in production, even to test a fix.

## When there's no data

Don't fall back to a "sensible default".

- **Reviewing:** a finding that rests on real behavior and couldn't be checked keeps its evidence from the code, gets medium confidence, and lists the query or dashboard that would settle it under Not verified.
- **Fixing:** leave the value alone if nothing shows it's wrong. If the fix needs a new value, don't pick one. Ask the user, showing the exact query or dashboard that would settle it.
