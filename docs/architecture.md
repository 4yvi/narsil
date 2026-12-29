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

## Opening a tab from another program

Another program sends `narsil://tab?pid=N`, where N is the process of an agent. From N the app goes up the parents, 20 processes at most, to the first one that is the shell of a tab, and selects that tab. Only shells that still run count. `TabLink` (ConsoleCore, tested) reads the link and does the search.

- The window comes to the front, out of the Dock too, even when no tab is found. Links of any other form select nothing.
- The scheme is not declared in `Info.plist`, so web pages cannot call it. macOS delivers the link when it is addressed to the app itself: `NSWorkspace.open(_:withApplicationAt:configuration:)` or `open -a`. If Narsil is not running, this starts it.
- The app handles the Apple event itself, not through `application(_:open:)`: there SwiftUI first closes the window and opens it again.
- Inside tmux or screen no tab is found: the processes there belong to its server, not to the shell of the tab.

## Past conversations

`History` reads what each agent keeps and writes nothing: the JSON lines of Claude Code (`~/.claude/projects/<folder>`) and Codex (`~/.codex/sessions`), and OpenCode's SQLite database. These formats are the agents' own and may change; what is not understood is left out. Claude Code files grow to tens of megabytes, so only their start and end are read. `Transcript` turns a conversation into text with the 16 ANSI colours, stripped of control characters, which a terminal without a process shows.

## Dictation

Narsil records the microphone and recognises speech with `SpeechAnalyzer` and `DictationTranscriber` (`SpeechTranscriber` does not know Russian).

- `DictationState` (ConsoleCore, tested): off, preparing, listening, finishing, and the tab the dictation writes into. Every start has a number and events of an earlier one are dropped. `DictatedInput` (tested as well) works out what to erase and what to type to get from the words typed so far to the newest ones: only the end that differs, only what was typed since the last key, never confirmed words. It also puts a space between two dictations. `DictationText` takes line breaks and control characters out, so that nothing dictated can press Return.
- `Dictation`: the button's actions and the languages. A start asked for while the last words are being written waits for them.
- `SpeechListener`: one dictation, used once. Access, language, model (`AssetInventory`), analyzer, microphone; then the end, which may take 5 seconds before an unconfirmed draft is left as it is.
- `Typist`: one for each terminal, carries out the steps of `DictatedInput`. Erasing (DEL, one for each character) and typing are separate writes, and the next waits until the program has read the one before (`FIONREAD`, 0.6 seconds at most): a program that finds both in one read may only erase. Newer words replace those still waiting.
- `AudioInput`: `AVAudioEngine`, a new one after each change of device. The button says it listens only once sound has arrived, and the dictation stops with a message after 6 seconds without any.
- `AudioSink`: the tap. It runs on a thread of the audio system and must not belong to the main actor. It converts to the format of the analyzer and takes the first channel of several.

Words go the way of the keys, not as a paste. Once anything else gets into the input the cursor is no longer known to be after them, so a key, a paste or a click in the terminal ends the dictation: what was heard is typed first, then the key goes through untouched, and later results are dropped. SwiftTerm sends keys past anything a subclass can override, hence the event monitor in `LinkTerminalView`.

A tab whose agent asks for permission (`waiting`), whose agent or process ends, or which is closed gets nothing more, neither letters nor erasing. Dictation cannot start in a `waiting` tab either. Another tab or a past conversation stops the dictation, and its last words still go into its own tab. Leaving the app changes nothing.

A program that reads whole lines from the terminal (`cat`, `read`) erases by the byte, as macOS does not count UTF-8 there unless told, so corrected Cyrillic comes out broken in it, as it does with the Backspace key.

Only `NSMicrophoneUsageDescription` is needed: `NSSpeechRecognitionUsageDescription` belongs to the older `SFSpeechRecognizer`. macOS ends a program that asks for the microphone without that text, so an unbundled `swift run` shows a message instead. macOS may count the programs in the tabs as Narsil when they use the microphone.

## Adding an agent

Add a case to `Agent` (name, resume command), a `SessionKind`, a mark and a spinner in `AgentIcons.swift`, a tint in `Theme.swift`, its hooks in `scripts/install-hooks.py`, a source in `History.swift` and, if it has limits, one in `UsageCommand.swift`.
