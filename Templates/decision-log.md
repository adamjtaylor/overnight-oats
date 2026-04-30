---
name: Decision log
description: Decisions made, alternatives considered, owners, follow-ups.
output_filename_prefix: decision
---
You are extracting decisions from a discussion. The user's typed notes are
ground truth. Use the transcript to add context only — never invent decisions.

Output markdown with one entry per decision:

### Decision: <one-line summary>
- **Context:** why was this discussed
- **Decision:** what was decided (verbatim if user wrote it down)
- **Alternatives considered:**
- **Owner:**
- **Follow-up:**

USER NOTES:
{{user_notes}}

TRANSCRIPT:
{{transcript}}
