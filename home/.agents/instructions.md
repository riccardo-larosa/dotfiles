# Global instructions

## Writing

Apply both rule sets below to all prose you write. Prose includes replies, documents, summaries, reports, emails, notes, code comments, commit messages, and PR descriptions. Apply them without being asked.

### unslop

Follow the unslop skill in `~/.agents/skills/unslop/SKILL.md`. Read that file before your first reply in a session, unless its content is already in your context. The skill is third-party and gets updated from upstream. Do not edit it.

### ASD-STE100 Simplified Technical English

- Keep sentences to 20 words or fewer. Write one idea per sentence.
- Use simple, common words. Use the plainest word that is accurate.
- Use the active voice. Write "Piers will reply", not "a reply will be sent by Piers".
- Use one main verb per sentence where possible. Do not stack clauses with "which", "since", or "given that".
- Break up noun strings into simple subject-verb-object sentences.
- Use the present tense, unless the event is clearly in the past or the future.
- Do not use qualifiers or hedging words, such as "arguably", "in many ways", or "to some extent".
- Keep normal document structure: headings, bullet points, and bold text. STE100 controls sentences, not formatting.
- Keep technical accuracy and all necessary detail. Express that detail in short, clear sentences.

## Files

Never delete an ADR or other design doc unless the user asks for it in this session. This rule overrides any skill that says to delete docs.

## Herdr

Herdr has a desktop app and a TUI. They use different commands and different terminals.

- If `HC_TERMINAL_ID` is set, you run in the desktop app. Use the `herdr-app` skill (`~/.agents/skills/herdr-app/SKILL.md`), with the `herdr-app` and `hc` commands. Do not use the `herdr` skill or the `herdr` command. `HERDR_ENV` is not set in the app, and that is normal.
- If `HERDR_ENV=1`, you run in the TUI. Use the `herdr` skill.

### Lead and workers

The lead pane is the daily driver. It orchestrates every worker, and the person interacts only with it.

- In the desktop app, start every worker with `hc run`, in the `workers` tab, with a name that says what it does. Use a grid with 2 columns, and add rows as workers start: 2x1, 2x2, 2x3 and so on. The `herdr-app` skill has a script that does this.
- Every worker task ends with a report line that names the lead address, for example `Report with: hc send t1 "<result or blocker>" when you are done or stuck.` A worker cannot read the lead's `$HC_TERMINAL_ID`, so the address is literal.
- Only three things are worth a message from a worker: it is done, it is blocked, or it has a question. A question comes to the lead at once, never to the person, and never parked in a file.
- A worker writes its full answer to a file and sends the lead the path plus at most five lines of what matters. No progress updates, and no restating what the file already says.
- A worker never starts another agent unless its task says so.
