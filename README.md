![Narsil: agents noticed in tabs, their statuses, plan limits, dictation, past conversations and themes](docs/screenshots/hero.gif)

<a href="https://4yvi.ru/videos/narsil-en.mp4"><img src="docs/watch.svg" width="222" height="76" alt="Watch the video"></a>

<img src="docs/icon.png" width="128" alt="">

# Narsil

[![CI](https://github.com/4yvi/narsil/actions/workflows/ci.yml/badge.svg)](https://github.com/4yvi/narsil/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A native macOS terminal for working with coding agents: Claude Code, Codex and OpenCode. Every tab shows what its agent is doing. Written in SwiftUI with Liquid Glass. English | [Русский](README.ru.md)

> Early development. Claude Code support is used daily; Codex and OpenCode have seen less testing, see [Agents](#agents).

![Narsil with a Claude Code tab](docs/screenshots/claude.png)

## Features

- **Projects** in the sidebar, each with any number of terminals. Open a folder in Finder or add a terminal with one click.
- **Tabs of all folders** stay on top, ⌘1–9 jump to any of them. A tab is named after its folder, or after the program running in it.
- **Agents are noticed on their own**: type `claude`, `codex` or `opencode` and the tab gets the agent's mark.
- **Status on every tab**: a spinner while the agent works, "?" when it needs you, a tick when it is done.
- **Three themes**: Clear is the default; pick another in View > Appearance, or Match System to follow macOS between Light and Dark. Clear keeps the terminal, the sidebar and the tabs black and shows the desktop through the rest of the window; Light does the same in white. Set the agent to follow the terminal (in Claude Code, `/theme` > Auto) so that its own colours switch too.
- **Keep awake**: the sun in the top right corner keeps the screen on and the Mac awake while an agent works. While it does, the sun shimmers and pixels run round the button. Closing the lid still sleeps the Mac.
- **Dictation**: the round microphone button at the foot of the sidebar (⇧⌘D) turns speech into text in the current tab, on your Mac. The words are typed straight into the input as you speak, and the end of the phrase is corrected there while the recognition makes up its mind. Return sends what is typed and ends the dictation; so does any other key, a paste, a click in the terminal, or an agent asking for permission. The button stops it and types the last words. While an agent waits for your answer, dictation is off in its tab. Right-click the button to choose the engine and the language, or open the settings. Automatic, which names its choice in brackets, takes GigaAM v4 by Sber when the dictation language is Russian: it understands English terms inside Russian speech and puts punctuation. Its model, about 253 MB, is downloaded from Hugging Face at the first use. Words said in the last half a second before you press Return may not make it into the input; the button types them. Other languages go to Apple's recognition, one at a time; a missing one is downloaded from Apple, English terms inside another language are often misheard, and punctuation may be missing. See [how the engine was chosen](#how-the-dictation-engine-was-chosen). Colours flow round the button while Narsil listens, also when you switch to another app; another tab ends it. macOS Dictation stays in the Edit menu.
- **Reading aloud and copying**: under each finished message of the agent there are two small buttons, as soon as its end is on screen. The speaker reads the message aloud; meanwhile a stop button stands in its place. The next click starts from the beginning, and a click under another message goes over to that one. The button beside it copies the message as the agent wrote it, in Markdown. Code blocks and tables are only named, and links are read by their text. By default the voice is the best one macOS has installed for Russian or English; better ones can be downloaded in the Accessibility settings of macOS. For Russian you can choose GigaEdge by Sber instead, female or male: choosing it downloads its model, about 306 MB, from Hugging Face, and macOS reads until it is there. See [how the voice was chosen](#how-the-reading-voice-was-chosen). The speed goes from 0.75× to 2× and counts from the next message on. The voice and the speed are in the context menu of the round microphone button and in the settings. The volume is in the settings only: GigaEdge follows it at once, a voice of macOS from the next paragraph on. Another tab, closing the tab or starting dictation stops the reading. It works with Claude Code, Codex and OpenCode, but **with Codex it has not been tried live**.
- **Settings** (⌘,): the theme, keeping the Mac awake, dictation and reading in one window. The menus and buttons for the same things stay where they were.
- **Notifications** and a Dock badge when a tab that needs you is not in front.
- **Links to tabs**: another program on your Mac can open the tab that a process runs in, see [docs/architecture.md](docs/architecture.md#opening-a-tab-from-another-program).
- **Plan limits** at the foot of the sidebar: session, week and per-model, with the time they reset. A bar turns red at 90%.
- **Restored after a restart**: the same folders and tabs, and the agents resume their conversations.
- **Past sessions**: unfold Recent under a folder to see its past conversations with any agent, five at a time with arrows to older ones, read one as it looked in the terminal, and press Restore (⌘Return) to continue it.
- **Links**: ⌘-click opens a web address; a file path is shown in Finder.
- A colour palette made to be read on a dark window.

## Themes

Clear, the picture above, is the default. Light also shows the desktop through the window; Dark is solid.

![The light theme](docs/screenshots/light.png)

![The dark theme](docs/screenshots/dark.png)

## Past sessions

![A past Claude Code session on screen](docs/screenshots/history.png)

## Statuses

![Every agent in every status](docs/screenshots/statuses.gif)

## More screenshots

| OpenCode asks for permission | Codex is done |
| --- | --- |
| ![OpenCode](docs/screenshots/opencode.png) | ![Codex](docs/screenshots/codex.png) |

| A plain terminal |
| --- |
| ![Terminal](docs/screenshots/terminal.png) |

Screenshots use invented data: `Narsil.app/Contents/MacOS/Console --demo`.

## How the dictation engine was chosen

Dictation in Narsil is mostly for giving tasks to agents, and in Russian such a task is full of English: commit, pull request, endpoint, Claude Code. So in December 2026 six engines were compared on exactly that, all of them running on the Mac itself.

| Engine | Terms understood, of 136 | English insertions, of 30 | Word errors in plain Russian |
| --- | --- | --- | --- |
| **GigaAM v4** (Sber), whole phrase | **125** | **22** | 0% |
| TinyASR (Telegram) | 106 | 17 | 3.9% |
| Nemotron 3.5 (NVIDIA), streaming | 94 | 7 | 5.9% |
| T-one (T-Bank), streaming | 71 | 1 | 1.0% |
| Apple | 67 | 10 | 1.0% |

The sixth, Whisper turbo, took about 5 seconds a phrase on a busy Mac and was dropped before a full run.

- **What was measured.** 64 phrases on an M1 Pro: tasks with developers' terms, plain Russian, and Russian with English insertions. A term counts as understood when it is recognisable, in Latin or Cyrillic letters.
- **Why not streaming.** On a quarter of the phrases GigaAM understood 32 terms of 36 as a stream and 35 when it heard the phrase whole. It reads 6 seconds of speech in about 0.1 s, so Narsil reads the whole phrase again about every 0.4 s: the words still appear as you speak, and get corrected.
- **Why Apple stays.** It covers many languages and needs no model of ours, so Automatic keeps it for everything but Russian. English on its own was not compared.
- **How far to trust it.** The phrases were spoken by a speech synthesiser, not by people, and only 8 of them were plain Russian, so 0% and 1% there are the same. On recordings of real speech, which had no reference text to count against, Apple left out whole pieces of phrases and GigaAM did not. In the finished app's own recogniser the result was 123 of 136. Once in 64 phrases it lost the beginning of an unclear phrase with pauses.

## How the reading voice was chosen

The Russian voice that macOS uses by default was tiring to listen to. So in December 2026 other voices read the same answer of an agent, 17 to 25 seconds of Russian with commit and GitHub in it, on an M1 Pro.

| Voice | Model | Time to make it | Licence |
| --- | --- | --- | --- |
| **GigaEdge** (Sber) | 306 MB, both voices | **2.7 s**, first sound after about 0.4 s | **MIT** |
| Silero v5 | 145 MB | 0.2–0.5 s | non-commercial |
| Piper, Denis and Dmitri | 63 MB a voice | 1–2.5 s | CC0 |
| Tiny Vanya | about 150 MB a voice | 1–2.5 s | OpenRAIL |
| Supertonic 3 | about 400 MB | 4–6 s | OpenRAIL |
| Vosk | about 900 MB | 5–13 s | Apache 2.0 |
| Qwen3-TTS | about 1.6 GB | 10–22 s | Apache 2.0 |

- **Why GigaEdge.** By ear it was the best of those that run on the Mac. It also reads English words, file names and numbers inside Russian text as they are written, while Silero and Vosk were given them spelled in Cyrillic. And its licence lets anybody use it.
- **Why nothing in the cloud.** ElevenLabs sounded better still. But it costs money for every message, and the answers of your agents would leave the Mac.
- **Why macOS stays the default.** It needs no download and reads English too, which GigaEdge is not made for.
- **How far to trust it.** One person, the author, chose by ear; it was not a blind test, and no score was counted. The times are rough: each voice ran in its own program, some of them with their start, and only GigaEdge was measured with the library that Narsil uses. MAT-TTS, Kokoro-ru and Caesura were heard only in the samples of their authors, with another text.

## Install

Requires macOS 26 or later on Apple silicon. Download the `.dmg` from [Releases](https://github.com/4yvi/narsil/releases/latest), or build from source (Xcode 26 or later). The agent hooks are installed by a script from the repository, so clone it either way.

```sh
git clone https://github.com/4yvi/narsil.git
cd narsil
scripts/build-native.sh        # optional, needs cmake: the libraries for GigaAM and GigaEdge
scripts/package.sh --install   # /Applications/Narsil.app
scripts/install-hooks.py       # connect the agents you have
```

`build-native.sh` downloads ONNX Runtime and builds [audio.cpp](https://github.com/0xShug0/audio.cpp) from a pinned commit, which takes a few minutes. Without it dictation uses Apple's recognition only, and messages are read by the voices of macOS only.

The app is ad-hoc signed (no paid Apple Developer ID). If macOS blocks a downloaded build, run:

```sh
xattr -dr com.apple.quarantine /Applications/Narsil.app
```

## Agents

`scripts/install-hooks.py` changes only what is needed for the agents found on your Mac, keeps your own hooks and copies each settings file before changing it. `--remove` undoes it. Everything it installs does nothing outside Narsil: only its terminals set `NARSIL_STATUS`. Run it again after installing another agent.

| Agent | What is installed | Plan limits | Tested with |
| --- | --- | --- | --- |
| Claude Code | hooks in `~/.claude/settings.json` | `claude -p /usage`, no model is called | a Pro subscription |
| Codex | hooks in `~/.codex/hooks.json`; trust them once with `/hooks` | `codex app-server`, needs a ChatGPT sign-in | hooks with Codex 0.179 against a stub server; **limits are untested** |
| OpenCode 2 | a TUI plugin in `~/.config/opencode/plugins/narsil/` | OpenCode Go only: put your key in `~/Library/Application Support/Narsil/opencode-go.key` | 2.4.1 with a free model; **limits are untested** |

Reports of what breaks with Codex and OpenCode are especially welcome.

## Privacy

No accounts and no analytics. Narsil keeps its list of folders and tabs in `~/Library/Application Support/Narsil`. The microphone is recorded only while you dictate, speech is turned into text on your Mac, and Narsil stores no sound. The programs that run GigaAM and GigaEdge have no access to the network; the app itself downloads their models from `huggingface.co` once, when you first use them, into `~/Library/Application Support/Narsil/Models`. It asks for the microphone at the first dictation; macOS may take that permission to cover the programs running in its tabs too, and may ask again after an update, as the app is ad-hoc signed. You can take it back in System Settings > Privacy & Security > Microphone. To show plan limits it runs the agents' own commands at launch and after they work, at most once a minute; for OpenCode Go it calls `opencode.ai` with the key you gave it. Recent reads the histories the agents keep on your Mac (`~/.claude/projects`, `~/.codex/sessions`, OpenCode's database), only reads them, and sends nothing anywhere. While a terminal with an agent is on screen, the end of its conversation is read there too, to find the messages to read aloud or copy; the voices of macOS and of GigaEdge speak on your Mac.

## Keys

| Keys | |
| --- | --- |
| ⌘1–9 | go to a tab |
| ⌘T / ⌘N | new terminal / new Claude Code |
| ⌘O | add a folder |
| ⌘W | close the tab |
| ⇧⌘D | start or stop dictation |
| ⌃⌘S | show or hide the sidebar |
| ⌘, | settings |

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/architecture.md](docs/architecture.md).

## Author

<img src="docs/author.gif" width="113" align="left" alt="">

Narsil is made by **Alexey Trofimov**.

[4yvi.ru](https://4yvi.ru) · [Other projects](https://github.com/4yvi?tab=repositories) · [Report a bug](https://github.com/4yvi/narsil/issues)

<br clear="left">

## License

[MIT](LICENSE). Third-party components: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
