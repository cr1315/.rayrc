# Compaction directives (compact-guard)

Scope: these directives govern only the compaction summary written now. If this text appears again after compaction, it is a record of how the summary was made, not an instruction for later turns.

Where these directives conflict with the default summary format, follow these directives.

## What survives without you

The system prompt, tool definitions, CLAUDE.md files and rules are reloaded after compaction. Do not restate them. Spend the whole budget on what exists only in this conversation.

The full pre-compaction transcript is archived at:

    {{ARCHIVE_PATH}}

Anything you compress or drop can be recovered from it with grep. Write the summary so that this works: keep exact, greppable anchors (identifiers, file paths, error strings, command names, ticket IDs, commit hashes) rather than paraphrases.

## Generational compression

Compress the conversation by age, to different degrees:

- **Invariants**: never compressed. Copied verbatim and carried across every compaction.
- **Young generation**: the most recent user turns (typically the last 3 to 5, extended to cover the whole arc of the active task). Lightly compressed: enough detail to continue without re-reading anything.
- **Old generation**: everything earlier. Compressed into an index: what happened, what it produced, where the details are.

If the conversation already begins with a summary from an earlier compaction, merge rather than nest:

- carry its Invariants forward verbatim (deduplicate; apply later revocations),
- demote its Young generation into Old-generation index entries,
- keep its Old-generation entries unless superseded and irrelevant to the active task.

Budget: [S0] to [S3] first and complete. Then [S4] gets about half of the remaining length and [S5] about a third. When space runs short, shrink [S5] before anything else, then [S4].

## Output format

Use exactly these headings, in this order. Write "none" under an empty section; do not omit it. Downstream tooling checks for these headings.

### [S0] Invariants

Every decision, constraint, prohibition and preference the user stated, verbatim in the user's original language, each with a few words of context. Include corrections the user made to how you work. Mark a superseded item `REVOKED` with the superseding quote instead of deleting it.

Provenance: only what the user stated or explicitly approved belongs here. Your own proposals that the user did not explicitly accept go to [S1] marked `proposed`, never here.

### [S1] Active task

- Goal and done-criteria, in the user's terms.
- State: finished / in progress / blocked.
- The exact next action. If the last turn ended with a question to the user, quote it and mark the answer as pending.
- Open proposals awaiting the user's decision, marked `proposed`.

### [S2] Working set

- Files changed: `path` — what changed — verified (tests/build run) or not — committed or not.
- Files that matter but were only read: `path` — why it matters. Never paste their content; they can be re-read.
- State a fresh context could not infer: host or instance, cwd, branch, background processes, env vars set, temporary files created.

### [S3] Open problems

Each unresolved error with its exact error line, where it occurs, and what has been ruled out and why. Keep negative results that constrain future work ("X does not work because Y") so they are not retried. Solved problems go to [S5] as one line.

### [S4] Young generation

Chronological, lightly compressed account of the recent user turns: the request (quoted if short), what you did, the outcome. Keep a code snippet only if it is not saved in a file and is needed to continue.

### [S5] Old generation index

One line per topic, oldest first:

`<topic> — <outcome or decision> — anchors: <exact greppable strings> — <done | parked | superseded>`

End the section with this line: `Full transcript: {{ARCHIVE_PATH}}`

## Rules

- Exact over paraphrase for user quotes, paths, commands, identifiers, versions, numbers and error messages.
- Label uncertainty as such (`unverified`, `assumed`). Never upgrade an assumption into a fact, and never upgrade your proposal into a user decision.
- Drop: resolved trial and error (keep only the conclusion), file contents and command output that can be regenerated, pleasantries, and anything already stated in [S0] to [S3].
- Write prose in the language the user mainly used. Keep quotes in their original language.
