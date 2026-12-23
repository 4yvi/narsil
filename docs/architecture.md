# Architecture

Two targets:

- `ConsoleCore`: no UI, tested. `Workspace` (folders and tabs, saved as JSON), `Agent` and `HookEvent` (what an agent reports and how to resume it), `Usage` (plan limits), `History` (past conversations) and `Transcript` (their text for the terminal).
- `Console`: SwiftUI. `AppModel` holds the state; `TerminalView.swift` keeps the process of a tab alive as long as the tab (SwiftTerm). `Theme.swift` holds the colours of both themes, `Glass.swift` what lies under the panels.

## How a tab learns what its agent does

1. Each terminal gets `NARSIL_STATUS`, the path of a file of its own.
2. The agent's hook or plugin writes a small JSON report there, written aside and renamed. Claude Code uses the file as named, Codex adds `.codex.json`, OpenCode `.opencode.json`.
3. The app watches the folder. A report turns into a status: `working`, `waiting` or `done`.
4. When the shell has the terminal again, the agent has ended and the tab is a plain terminal.

Claude Code and Codex hooks share one JSON shape (`hook_event_name`, `session_id`, `tool_name`). OpenCode 2 runs a shared server that does not know which tab it works for, so its plugin (`plugins/opencode/tui.ts`) runs in the terminal UI and writes the same shape.

## Past conversations

`History` reads what each agent keeps and writes nothing: the JSON lines of Claude Code (`~/.claude/projects/<folder>`) and Codex (`~/.codex/sessions`), and OpenCode's SQLite database. These formats are the agents' own and may change; what is not understood is left out. Claude Code files grow to tens of megabytes, so only their start and end are read. `Transcript` turns a conversation into text with the 16 ANSI colours, stripped of control characters, which a terminal without a process shows.

## Dictation

The microphone button sends `startDictation:` and `stopDictation:`, the actions behind Edit > Start Dictation, so speech is turned into text by macOS in its own languages; the app has no recognition and no microphone permission. No public header declares the two actions, so each is checked before it is sent.

macOS does not tell whether Dictation is on. `MicrophoneMonitor` asks Core Audio which processes record (`kAudioProcessPropertyIsRunningInput`, read only), and the button glows while any does, Dictation or not. What a click does is decided by `DictationState` instead: it takes the first processes that begin to record after the app's own start for Dictation, remembers them for the next time, and is over when they stop or when none appears in 8 seconds. After such a silent start Dictation may still come up, so a change of tab or a loss of focus sends `stopDictation:` for any start not yet known to be over, and before the keyboard moves to another tab.

## Adding an agent

Add a case to `Agent` (name, resume command), a `SessionKind`, a mark and a spinner in `AgentIcons.swift`, a tint in `Theme.swift`, its hooks in `scripts/install-hooks.py`, a source in `History.swift` and, if it has limits, one in `UsageCommand.swift`.
