---
name: paperless
description: Find and read documents the user shared from Paperless-ngx with this workspace. Use when a task needs a letter, form, notice, contract or other filed document, or the user mentions Paperless.
---

# Paperless documents

The workspace's `AGENTS.md` names its Paperless agent, for example `Paperless agent: health`.
That agent can only see documents the user tagged for it, so a document you can't find has not been shared.
Ask the user to tag it `agent:<agent>` instead of looking elsewhere.

Run the script in this skill's directory from inside the workspace.
It reads the agent from the nearest `AGENTS.md` at or above the current directory:

```bash
paperless.sh meta                    # correspondents and document types in use, with counts
paperless.sh list [filters] [query]  # id, date, title, correspondent, type, tags
paperless.sh show <id>               # metadata, notes and the OCR text
paperless.sh file <id>               # original file in a temp dir; prints the path
```

## Find the document

1. Run `meta` to learn the exact correspondent and document type names.
2. Narrow `list` with filters before reading anything:
   - `--correspondent NAME` and `--type NAME`: exact names from `meta`, case-insensitive.
   - `--from YYYY-MM-DD` and `--to YYYY-MM-DD`: created date range, inclusive.
   - `--similar ID`: documents similar to one you already found, closest first.
3. Add a full-text query for content.
   Put it in single quotes, so the shell keeps its `"` and `*`: `paperless.sh list '"exact phrase" OR Rechn*'`.
   It searches title, OCR text, correspondent, type and tags, but notes only through `notes:`.
   It supports:
   - words, all required by default: `Haushaltshilfe Genehmigung`
   - `OR`, `NOT` and `"exact phrase"`
   - wildcards: `Rechn*`
   - fields: `correspondent:sbk`, `correspondent:"acme corp"`, `type:letter`, `tag:...`, `notes:...`, `created:[2025-01-01 to 2025-12-31]`, `created:2025`

Filters and a query can be combined, except `--similar`, which works only without a query.
When Paperless rejects a request, the script prints its reason.
Documents are often in German, so search with German terms.

## Read it

4. Read the best match with `show`.
   The OCR text is usually enough.
5. Use `file` only when the OCR text is missing or unreadable and you need to look at the scan itself.
   Delete the temp directory as soon as you're done with it.

Never write document contents, or files from `file`, into the workspace.
Quote or summarize what the task needs in your answer instead.
Never read or use another agent's token, and never run the script from another workspace's folder to reach its documents.

When no token exists for the agent, tell the user which file is missing: `~/.config/paperless/agent-<agent>.token`.
