# Architecture

Targets:

- `ConsoleCore`: no UI, tested. `Workspace` (folders and tabs, saved as JSON), `Agent` and `HookEvent` (what an agent reports and how to resume it), `Usage` (plan limits), `History` (past conversations) and `Transcript` (their text for the terminal).
- `Console`: SwiftUI. `AppModel` holds the state; `TerminalView.swift` keeps the process of a tab alive as long as the tab (SwiftTerm). `Theme.swift` holds the colours of both themes, `Glass.swift` what lies under the panels.
- `SpeechCore`: no UI, tested. What the app and the two helpers share: how speech is cut into phrases (`LivePhrase`), their pipe (`SpeechWire`), the files of the models (`ModelCatalog`), and how a helper shuts the network for itself (`Surroundings`).
- `narsil-speech` (`Sources/NarsilSpeech`): the helper that runs GigaAM on ONNX Runtime. Built only when `scripts/build-native.sh` has put the library into `Vendor`; without it dictation uses Apple only.
- `narsil-voice` (`Sources/NarsilVoice`): the helper that reads aloud with GigaEdge on audio.cpp. Built on the same condition; without it only macOS reads.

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

## Reading messages aloud

- `LiveConversation` (ConsoleCore, tested): which conversation a tab is in, from the reports (`session_id`, and `transcript_path` from Claude Code and Codex). An agent run by the agent of the tab writes into the same file, so in the middle of a turn a new conversation counts only after `/clear` or a resume. An interrupted turn is not reported, so an agent quit after one and started again within a second is noticed only at its next notification, `/clear` or resume. The conversation is kept until the tab is closed. A path counts only for a plain `.jsonl` file. Without one, Codex's file is found by the id; OpenCode's database is read by the id.
- `SpokenMessages` (ConsoleCore, tested): which row of the screen belongs to which answer. The screen shows Markdown drawn by the agent, so only letters and digits are compared. All prompts, tool calls and answers are searched for the pieces of the screen, and the heaviest chain of pieces in the order of the conversation wins. That tells an answer from a prompt or an output with the same words. It also tells where the messages end: the last rows seen, with addresses and emoji, have to be what the message ends with in the file, and the row under them has to be empty. Where that is not certain there is no place.
- `SpokenText` (ConsoleCore, tested): what is said of a message.
- `MessageFinder`: an actor that reads the end of the conversation, only when it has changed (for OpenCode its `-wal` file too), and compares it with the screen. The text OpenCode is still writing is left out.
- `MessageButton`: one in each terminal, with a pair of buttons for each place: to read the message, or stop that, and to copy it. It asks `MessageFinder` at most once a second, and only while any part of the window can be seen. With every change of the screen it compares the rows of the messages it has places for, and hides the buttons of those that have moved; a spinner below them changes nothing. The tracking areas have no `.mouseMoved`: with it macOS 26 may send clicks nobody made.
- `Speaker`: one for the app. It reads with `AVSpeechSynthesizer`, a paragraph at a time, as an utterance keeps the volume it began with, or with GigaEdge, see below. `ReadingVoice` (ConsoleCore, tested) chooses: GigaEdge only for Russian and only once its model is there. Dictation and reading stop each other, so that the microphone does not hear the voice. The sample of the settings belongs to no tab, so another tab does not stop it.

### GigaEdge

- `narsil-voice MODEL VOICE SPEED` is one reading. Paragraphs come in on the standard input, one on a line, and the sound goes out on the standard output: bare Float32, 24 kHz, mono. The end of the process is the end of the sound, and what went wrong is the last line of the standard error. To stop, the app kills it. No memory is held between readings: loading takes about 0.3 s.
- It shuts the network like the other helper, and only then loads the library. When the app is gone, the next piece of sound ends it with `SIGPIPE`.
- A paragraph is given to the library whole: it makes the pauses between sentences itself, and the helper only those between paragraphs. A paragraph with nothing to say in it is passed over.
- `VoiceProcess` has the pipes, `VoicePlayer` the `AVAudioEngine`. The sound comes several times faster than it is heard, so the reading is over with the last buffer played, not with the process. After a change of the output device a new engine goes on with what has not been heard.
- GigaEdge speaks 10 to 14 dB more quietly than macOS. `VoicePlayer` makes it louder by `ReadingVoice.gain`, in the peak limiter of Apple, so that the peaks are not cut off. The volume of the settings comes after the limiter.
- If there is no sound (no start in 20 seconds, a broken model), macOS reads the message, the choice stays, and the settings say why. If it breaks off later, the reading stops with a message.
- `ModelStore` is the one place that downloads the model, with its state for the menu and the settings. Choosing a voice starts it; cancelling or deleting the model goes back to macOS. `ModelCatalog.reading` is apart from `ModelCatalog.dictation`, so that neither brings the files of the other.
- `ReadingSpeed` has the numbers for each engine: neither `AVSpeechUtterance.rate` nor the `speed` of GigaEdge is a true factor, so they were found by measuring the length of speech.

A message that is not in the file yet has no button. In OpenCode, a conversation chosen from its list is known only after the next prompt.

## Settings

`SettingsWindow` is a panel, as About is, and not a `Settings` scene: the main window is found as the only titled window that is no panel. Both close with it, or the app would not end. ⌘W closes the one in front; the commands for tabs and dictation bring the main window forward first. `SettingsView` changes the same properties of `AppModel`, `Dictation` and `Speaker` as the menus do.

## Dictation

Narsil records the microphone and recognises speech on the Mac with one of two engines: Apple's `SpeechAnalyzer` and `DictationTranscriber` (`SpeechTranscriber` does not know Russian), or GigaAM. `DictationEngine` (tested) chooses: Automatic takes GigaAM for Russian.

- `DictationState` (ConsoleCore, tested): off, preparing, listening, finishing, and the tab the dictation writes into. Every start has a number and events of an earlier one are dropped. `DictatedInput` (tested as well) works out what to erase and what to type to get from the words typed so far to the newest ones: only the end that differs, only what was typed since the last key, never confirmed words. It also puts a space between two dictations. `DictationText` takes line breaks and control characters out, so that nothing dictated can press Return.
- `Dictation`: the button's actions and the languages. A start asked for while the last words are being written waits for them.
- `SpeechListener`: one dictation, used once. Access, language, recognizer, microphone; then the end, which may take 5 seconds before an unconfirmed draft is left as it is.
- `Recognizer`: what turns the sound into drafts and phrases. `AppleRecognizer` (model from `AssetInventory`, analyzer) and `GigaRecognizer`, see below.
- `Typist`: one for each terminal, carries out the steps of `DictatedInput`. Erasing (DEL, one for each character) and typing are separate writes, and the next waits until the program has read the one before (`FIONREAD`, 0.6 seconds at most): a program that finds both in one read may only erase. Newer words replace those still waiting.
- `AudioInput`: `AVAudioEngine`, a new one after each change of device. The button says it listens only once sound has arrived, and the dictation stops with a message after 6 seconds without any.
- `AudioSink`: the tap. It runs on a thread of the audio system and must not belong to the main actor. It converts to the format of the recognizer and takes the first channel of several.

Words go the way of the keys, not as a paste. Once anything else gets into the input the cursor is no longer known to be after them, so a key, a paste or a click in the terminal ends the dictation: what was heard is typed first, then the key goes through untouched, and later results are dropped. SwiftTerm sends keys past anything a subclass can override, hence the event monitor in `LinkTerminalView`.

A tab whose agent asks for permission (`waiting`), whose agent or process ends, or which is closed gets nothing more, neither letters nor erasing. Dictation cannot start in a `waiting` tab either. Another tab or a past conversation stops the dictation, and its last words still go into its own tab. Leaving the app changes nothing.

A program that reads whole lines from the terminal (`cat`, `read`) erases by the byte, as macOS does not count UTF-8 there unless told, so corrected Cyrillic comes out broken in it, as it does with the Backspace key.

Only `NSMicrophoneUsageDescription` is needed: `NSSpeechRecognitionUsageDescription` belongs to the older `SFSpeechRecognizer`. macOS ends a program that asks for the microphone without that text, so an unbundled `swift run` shows a message instead. macOS may count the programs in the tabs as Narsil when they use the microphone.

### GigaAM

The model reads whole phrases and is fast enough (0.1 s for 6 s of speech on an M1 Pro) to read the open one again and again, so there is no streaming model.

- `ModelDownloader` brings the five files at the first dictation, from a fixed revision, and compares their SHA-256 before they get their names. They lie in `Application Support/Narsil/Models`, whatever `CONSOLE_HOME` says. If that fails under Automatic, the same dictation goes on with Apple.
- `GigaHelper` keeps one process of `narsil-speech` for 5 minutes after the last dictation. Every dictation is a run with a number; lines of another run or of a process already given up are dropped. A process that is not ready in 20 seconds, or does not answer a cancel in 2, is ended. A crash ends the dictation with a message, and the next one starts a new process.
- `SpeechProcess` has the pipes. The app's ends are closed on exec, or the shells of the tabs would hold them open, and writing to a dead process gives an error instead of `SIGPIPE`.
- The helper first runs itself anew inside `sandbox-exec` without the network, and only then reads its input and loads the library. It leaves when its input closes.

To the helper go frames, little-endian: `u8 kind, 3 zero bytes, u32 n`, then the body. 1 `start` (n is the number of the run), 2 `audio` (n samples, Float32, 16 kHz mono, 16000 at most), 3 `end` (recognise the rest), 4 `cancel`. Both of the last are answered with `done`. Back come lines of JSON: `ready`, `draft {run, text}`, `text {run, text}` (a phrase is over; empty when only its draft has to go), `done {run}`.

`LivePhrase` works on windows of 32 ms with the chance of speech from Silero VAD:

- A phrase ends after 3 seconds of silence: a cut at a short pause would put a full stop and a capital letter in the middle of a sentence. After 10 seconds half a second is enough, and at 20 it is cut in the longest silence of its second half.
- While someone speaks, a draft is read every 0.3 seconds or twice the time the last one took, without the punctuation at its end. Half a second into a pause the phrase is read once more, with punctuation, and that text stands if nothing else is said.
- Less than 0.25 seconds of speech is not recognised at all: on silence the model invents words.

`DictationText.repaired` writes names the model does not know as they are written (`клод код` is Claude Code). Only what is no word or phrase of its own may be in that list. It is applied to drafts too, or their end would be typed twice.

## Adding an agent

Add a case to `Agent` (name, resume command), a `SessionKind`, a mark and a spinner in `AgentIcons.swift`, a tint in `Theme.swift`, its hooks in `scripts/install-hooks.py`, a source in `History.swift` and, if it has limits, one in `UsageCommand.swift`.
