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

Narsil records the microphone and recognises speech with `SpeechAnalyzer` and `DictationTranscriber` (`SpeechTranscriber` does not know Russian).

- `DictationState` (ConsoleCore, tested): off, preparing, listening, finishing, and the tab the dictation writes into. Every start has a number and events of an earlier one are dropped. `DictationText` takes line breaks and control characters out, so that nothing dictated can press Return.
- `Dictation`: the button's actions and the languages. A start asked for while the last words are being written waits for them.
- `SpeechListener`: one dictation, used once. Access, language, model (`AssetInventory`), analyzer, microphone; then the end, which may take 5 seconds before an unconfirmed draft is written as it is.
- `AudioInput`: `AVAudioEngine`, a new one after each change of device. The button says it listens only once sound has arrived, and the dictation stops with a message after 6 seconds without any.
- `AudioSink`: the tap. It runs on a thread of the audio system and must not belong to the main actor. It converts to the format of the analyzer and takes the first channel of several.

Words are pasted (`pasteText`), bracketed if the program asks for it. Another tab, a past conversation or an ended process stops the dictation; the last words still go into its own tab if its process runs. Closing that tab drops them. Leaving the app changes nothing.

Only `NSMicrophoneUsageDescription` is needed: `NSSpeechRecognitionUsageDescription` belongs to the older `SFSpeechRecognizer`. macOS ends a program that asks for the microphone without that text, so an unbundled `swift run` shows a message instead. macOS may count the programs in the tabs as Narsil when they use the microphone.

## Adding an agent

Add a case to `Agent` (name, resume command), a `SessionKind`, a mark and a spinner in `AgentIcons.swift`, a tint in `Theme.swift`, its hooks in `scripts/install-hooks.py`, a source in `History.swift` and, if it has limits, one in `UsageCommand.swift`.
