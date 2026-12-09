---
name: loop-audit
description: Repeatedly runs /audit, fixes what it finds, and audits again until only rare, low-priority edge cases remain. Only runs when typed as /loop-audit.
argument-hint: "[audit scope] [lens or bundle,...] [--max n]"
disable-model-invocation: true
allowed-tools:
  - Bash(${CLAUDE_SKILL_DIR}/../audit/scripts/scope.sh *)
  - Bash(${CLAUDE_SKILL_DIR}/../audit/scripts/scanners.sh *)
---

# Loop audit

Audit, fix, and repeat until a full audit finds nothing worth fixing. Everything about how to audit comes from the `audit` skill, so this skill only adds the loop, the stop rules, and the record that survives between rounds.

**Arguments:** $ARGUMENTS

Read `${CLAUDE_SKILL_DIR}/../audit/SKILL.md` first. If it's missing, stop and tell the user to install the `audit` skill. Read it again at the start of any round where you can't see it in your context, because compaction may have removed it. In that file, `${CLAUDE_SKILL_DIR}` means the `audit` folder. Round 1 follows its Steps 2 to 6 at standard depth, and later rounds reuse Step 2's `context.md`. `--quick` isn't accepted here, because it can't see Medium findings and so can't prove the stop condition.

## Rules

- **Stay honest about "clean".** Use the outcome names under "Check the stop rules" exactly. A parked Critical or High, a Not verified lens, unread code, or a hit round cap all mean the work isn't clean, and the final message must say so first.
- **People decide what code can't.** Park those items (see Sort) and keep fixing everything else.
- **Fix the problem, not the neighborhood.** Make the smallest change that resolves each finding, plus the same flaw elsewhere. Loops that refactor create new findings forever.
- **Measure, don't guess.** Any number that depends on how the system really behaves comes from real data, never from a "sensible default". See "Set values from real data".
- **Don't commit, push, or deploy** unless the user asked.
- **Leave other work alone.** Other sessions may share this checkout. Don't stage, stash, reset, or revert, and don't touch files a fix doesn't need. If a file changed in a way you didn't expect, stop and report it.

## Start

1. Look for an unfinished ledger first: any `.claude/audits/loop-*.md` with `Status: running`. If one matches this request, continue from it, reuse its scope, lenses, and restore point, and skip the rest of Start. Say so.
2. Resolve the scope once with the audit skill's `scope.sh`, and keep that result for the whole loop. Never re-resolve it: after the first fix, `auto` would pick something else. Handle a failure, an empty scope, and `also_ahead` as audit Step 1 describes.
3. If the scope is an open PR, its branch must be checked out, or the fixes land on the wrong code. If it isn't, stop and tell the user.
4. If the code isn't the user's, such as someone else's PR, confirm before running its lint, tests, or binaries each round.
5. Create the ledger at `.claude/audits/loop-YYYY-MM-DD-<label>.md`, and add `.claude/audits/` to the git exclude as the audit skill describes. Do this while the user is present, because `.claude/` and `.git/` are protected paths that may prompt for approval. If they prompt, tell the user that an unattended run needs them approved for this session.
6. Record a restore point with `git stash create`. This changes nothing and prints a commit hash for tracked changes; if it prints nothing, use the hash from `git rev-parse HEAD`. That doesn't cover untracked files, so copy any in the scope to `.claude/audits/loop-YYYY-MM-DD-<label>-restore/`, keeping their paths.
7. State the worst-case cost before Round 1: agents per round from the audit skill's sizing table, times max rounds, times about 120k tokens. At full size that's about 4.8M tokens, plus any verifier and fix agents.
8. If the `personas` lens applies, settle the personas now, as audit Step 4 describes, while the user is present. If the list isn't saved, copy it to the ledger's `Personas` section. Every round uses that same list, and rounds never stop to ask about personas.
9. Find the real data sources now, while the user is present. Look for connected MCP servers and CLIs for APM and error tracking, log search, cloud and container metrics, job and queue dashboards, product analytics, and read-only database access (a replica or a read-only role). Check the project's docs and env files for which ones it uses. Run one cheap query against each to prove access works. Ask the user which ones the loop may query read-only while they're away, and list the approved ones in the ledger's `Data sources` section. Rounds never stop to ask about data access.

## Set values from real data

A guessed limit is a finding waiting to happen: too low and it breaks under real load, too high and it hides a problem or wastes money. So whenever a finding or a fix touches a value like these, measure first:

- Timeouts, retries, and backoff
- Memory and CPU limits, worker and pool sizes, concurrency
- Rate limits, batch and page sizes, queue and buffer sizes
- Scheduler, cron, and group timers, cache TTLs, polling intervals
- Alert thresholds and log or data retention

How to measure:

1. Query the approved sources for the real behavior over a window that includes peaks, ideally 30 days and never less than 7: p50, p95, p99, and max durations, peak memory per process, throughput, payload and row counts, and error and timeout rates. If it's a new code path with no history of its own, use the closest existing one.
2. Pick the value from that data with stated headroom, such as "p99 is 41s and max is 58s, so the timeout is 90s". Fall back to a provider's documented limit only when it caps the value.
3. Record the source, query, window, numbers, and the math in the ledger entry for that fix. Aggregates only: never copy customer rows, emails, or other personal data into the ledger, a report, or the chat.

Production access is read-only, always. Use a replica or a read-only role when one exists, bound every query by time and add a `LIMIT`, and avoid queries that scan or lock large tables during busy hours. Never write, migrate, or change config in production, even to test a fix.

If no approved source can answer the question, don't fall back to a default. Leave the value alone if nothing shows it's wrong. If the finding needs a new value, put it in Needs you with the exact query or dashboard that would settle it.

Use the same data to sort findings. A claim like "this timeout is too short" or "this job could run out of memory" gets checked against what production really does, then confirmed, re-rated, or dismissed.

## The ledger

The ledger is the loop's memory. Update it after every round, so the work survives context compaction or an interruption.

```markdown
# Loop audit: <project> — <scope label>
Status: running | clean | stopped: <reason>
Restore point: <hash>
Audit dir: <path>
Scope: <mode>, <diff_cmd>, <files>
Lenses: <all, or the selected ids>
Max rounds: <n>
Commit allowed: <yes or no>

## Personas
- `.claude/personas.md`, or the unsaved list for this loop
## Data sources
- <tool or connection>: what it can answer, read-only how
## Rounds
| Round | New Critical | New High | New Medium | Fixed | Newly parked | Tests |

## Open
## Not reached
- Areas the agents listed as unread
## Fixed
- [round] <lens> `file:line`: what was fixed (for a value: source, window, numbers, math)
## Needs you
- <severity> `file:line`: what's needed and why it needs a person
## Rare edge cases (left alone)
- `file:line`: the condition that triggers it, and why it's rare
## Dismissed
- `file:line`: why it isn't a problem
```

Identify a finding by its lens, file, and problem rather than its line number, since lines move.

## Each round

### 1. Audit

Run every selected lens that applies each round, because a fix in one area can break another. Use the audit skill's sizing table. Agents start with the `Not reached` list, so each round covers new ground. Use fresh agents every round, so they aren't anchored to earlier opinions. Add this to each brief:

```
This is round N of a fix loop. Also review the current fixes with: git diff HEAD
and the new files listed by: git ls-files --others --exclude-standard
Fixes can introduce new problems, so check them as closely as the original change.
Don't re-raise anything below unless the code it depends on has changed:
[Dismissed and Rare edge cases from the ledger]
When a finding depends on real behavior (durations, memory, load, data size,
error rates), check it read-only against these sources before rating it, and
cite the numbers. Never copy personal data out of them:
[Data sources from the ledger]
```

Run the project's lint and tests each round, starting them in the same message as the agents, since those agents only read. If the changed code can't be run, say so in the ledger and mark `tests` Not verified rather than reporting a pass. Run `scanners.sh` in Round 1 and again if dependencies changed, which overrides audit Step 3. Retake the app measurements and screenshots before the agents start if the last fixes touched UI.

Keep using the ledger's `Audit dir`, and redo audit Step 2 only if a fix changed a project rule file or the manifest. If that folder is gone, redo audit Steps 2 and 3. Use the audit skill's Step 6 to verify every round.

### 2. Sort

Put every finding in one bucket:

- **Fix:** every Critical, High, and Medium, unless it belongs in Needs you. Also any Low that's cheap to fix (effort S) and isn't a rare edge case.
- **Needs you:** a person has to act or decide. This covers rotating leaked secrets or anything outside the repo, including updates in another project, wording of legal text, pricing or plan changes, setting or changing the compatibility target, product or design choices with no clear answer, major dependency upgrades with breaking changes, migrations that destroy or rewrite data, and new designs for auth, sessions, payments, or schema when the repo has no pattern to follow. Don't invent a security design to clear a finding.
- **Rare edge case:** Low severity, and it needs unusual conditions or barely matters when it happens. Write down the condition. If you can't name one, it isn't rare.
- **Left open:** a Low that isn't rare and isn't cheap to fix. Keep it in Open, and list it in the final report.
- **Dismissed:** verification showed it's wrong or already handled.
- **Idea:** record it in the final report and don't build it.

A finding that comes back after being fixed gets one more attempt using a different approach. If it returns again, move it to Needs you.

### 3. Check the stop rules

Stop at the first one that applies:

| Outcome | When |
|---|---|
| **Clean** | This round found nothing in Fix, nothing Critical or High is in Needs you, and no lens is Not verified or code unread. |
| **Clean with caveats** | This round found nothing in Fix, but something above stays open. Name it in the outcome line. |
| **Round cap** | This was round `--max` (default 5, minimum 2). Apply any effort S fixes first and list them as not re-audited. Everything else stays Open. |
| **Stalled** | The Fix count was at least as high as the previous round's, two rounds in a row. |
| **Blocked** | Tests or the build stayed broken after two repair attempts, an unexpected file change appeared, or a usage limit ended the run. The ledger stays saved, so a later run can continue. |

### 4. Fix

Follow the audit skill's Step 8, including its parallel agents, working from highest severity down. A fix may touch files outside the scope when it has to. Add tests for changed behavior. Then run the tests covering those changes and repair anything that broke before starting the next round. Log each fix in the ledger with the files it changed.

Give the user one line per round: `Round 2: 1 High, 4 Medium, 5 fixed, 1 parked, tests pass.` Keep going without asking for approval.

## Finish

Write the report file from the audit skill's Step 7 using the last round's results, then mark the ledger's status. Use the chat format below instead of Step 7's, and don't ask which findings to fix. Show in chat:

- **Outcome first:** Clean, Clean with caveats, Round cap, Stalled, or Blocked, in one line. If anything Critical or High is parked, say "Not ready to ship" and why.
- **Needs you:** every item, with what to do. This is the main thing the user must read.
- **Round table:** the counts for each round.
- **What changed:** the fixes grouped by lens, and whether tests pass. For each value set from data, the numbers it came from.
- **Rare edge cases left alone:** each with its trigger, so the user can disagree.
- **Not verified:** what wasn't checked, and what would verify it.
- **Ideas:** a short list.
- **Personas to save:** any that aren't saved yet and any the reviewers suggested.
- **Files:** the ledger, the report, the restore point, and any restore folder, with how to restore: `git diff <restore point>` shows everything changed since the start.

State that nothing was committed, unless the user asked for a commit.
