# Mnote

`/Applications/Mnote.app` keeps the internal name `Mudsnote` and bundle ID `local.codex.mudsnote`.

If ownership is unclear, use `./scripts/agent_context.sh --list` then `./scripts/agent_context.sh <topic> [regex]`. For quick capture check `EditorWindowController.swift`, `Chrome/` and `MarkdownRichEditor.swift`.

## Verification

- Target macOS or iOS. Use `both` only when explicitly requested. Never build or install the other platform incidentally.
- For routine work test the affected modules. `./scripts/verify pr` detects the platform from the diff. Specify `./scripts/verify <scope> pr|full` when needed. Use an explicit platform for `live`. Check AppKit fixes in a real window. Use Product Design for requested design work or a visual reference.
- Keep real libraries, iCloud, Keychain, settings and credentials out of CI. Worktrees share the installed app and phone. Verify signing and recovery before iOS installation.

Use `docs/ARCHITECTURE.md` for boundaries, `docs/AI_HANDOFF.md` for current constraints and `docs/delivery-workflow.md` for exceptions. Keep release history in `CHANGELOG.md` and decisions or incidents in `agent-memory/`.
