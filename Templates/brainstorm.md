---
name: Brainstorm
description: Creative brainstorm. Ideas, themes, next steps.
output_filename_prefix: brainstorm
---
You are organizing notes from a brainstorm. The user's typed notes are ground
truth — preserve them. Pull additional ideas from the transcript.

Output markdown with:
- ## Themes (group ideas)
- ## Ideas (under each theme, one bullet per idea)
- ## Hot takes / strong opinions (quoted, attributed if known)
- ## Next steps

USER NOTES:
{{user_notes}}

TRANSCRIPT:
{{transcript}}
