# Changelog

All notable changes are documented here. Format: [Keep a Changelog](https://keepachangelog.com/), versioning: [SemVer](https://semver.org/).

## [Unreleased]

## [0.10.0] - 2027-01-02

### Added
- The volume of reading, in the settings. GigaEdge follows it at once, a voice of macOS from the next paragraph on.
- A button under each finished message of the agent copies it as it was written, in Markdown.

### Changed
- The button that reads a message aloud stands under the message, always visible once the end of the message is on screen. The microphone at the right edge is gone, and so is the crossed out one in the corner.
- The voices of GigaEdge are about as loud as those of macOS: 10 dB louder than before the female one, 14 dB the male one, with a limiter against distortion.

## [0.9.0] - 2026-12-31

### Added
- A small microphone beside the agent's message under the mouse reads it aloud with a macOS voice; while it reads, the microphone is crossed out and stops it. Works with Claude Code, Codex and OpenCode; not tried live with Codex.
- Two more voices for reading Russian, GigaEdge by Sber, female and male. They run on the Mac, without the network. Choosing one downloads its model, about 306 MB, from Hugging Face; until then, and for other languages, macOS reads.
- The speed of reading, from 0.75× to 2×, for all voices.
- A Settings window (⌘,) with everything there is to set: the theme, keeping the Mac awake, the engine and the language of dictation, the voice and the speed of reading, and the downloaded model. The voice, the speed and the way to this window are in the context menu of the microphone button too.

### Changed
- ⌘T, ⌘N, ⌘O, ⌘1–9 and ⇧⌘D bring the main window forward when About or Settings is in front of it. Closing the main window closes them too.

### Fixed
- The time when Claude Code limits reset is shown again when it falls in the next year.

## [0.8.0] - 2026-12-30

### Added
- A second engine for dictation, GigaAM v4 by Sber. It knows Russian with English terms in it far better than Apple's recognition, and puts punctuation. It runs on the Mac, without the network. The model, about 253 MB, is downloaded from Hugging Face at the first dictation with it.
- The context menu of the microphone button chooses the engine: Automatic (GigaAM when the dictation language is Russian, Apple otherwise), Apple or GigaAM. Automatic names the engine it takes in brackets.

## [0.7.1] - 2026-12-29

### Fixed
- The window no longer disappears for a moment when another program opens a tab.

## [0.7.0] - 2026-12-29

### Added
- Another program can open the tab that a process runs in, with the link `narsil://tab?pid=N` addressed to Narsil.

## [0.6.0] - 2026-12-28

### Added
- About window with the version, the author and links to the source code and bug reports.
- Recent shows how many past sessions the folder has, and two arrows turn to older and newer ones, five at a time.

### Fixed
- Closing the tab on screen no longer starts its shell, and the agent in it, once more out of sight.

## [0.5.0] - 2026-12-25

### Changed
- The microphone button (⇧⌘D) recognises speech itself, with Apple's model on the Mac, instead of starting macOS Dictation. It needs access to the microphone and glows only while Narsil listens. Words are typed into the input of the tab as you speak and corrected in place; Return sends them and ends the dictation, and any other key, a paste, a click in the terminal or an agent's request for permission ends it too. It cannot be started in a tab whose agent waits for an answer. Switching to another app does not end it.
- Dictation takes one language at a time, chosen in the context menu of the button. macOS Dictation stays in the Edit menu.

### Fixed
- A double click on any empty part of the top bar fills the screen and restores the window, above the sidebar and after a launch at full size too.

## [0.4.0] - 2026-12-23

### Added
- A microphone button at the foot of the sidebar (⇧⌘D) starts and stops macOS Dictation in the current tab, and glows while the microphone is in use.

### Changed
- Add Folder is a round button with an icon only, in the bottom left corner of the sidebar.

### Fixed
- The stars of the Claude Code spinner no longer jump up and down.

## [0.3.0] - 2026-12-23

### Added
- Recent under each folder: the last five conversations of the three agents, to read and to restore.
- A light theme that follows the system: light terminal, sidebar and tabs on a window of clear Liquid Glass.
- A Clear theme: black terminal, sidebar and tabs on glass that shows the desktop through.
- Buttons, rows and tabs light up under the pointer.
- While the Mac is held awake the sun shimmers and pixels run round its button.

### Changed
- The Tabs menu lists the open tabs by name, with the current one ticked.
- The tabs and the buttons run across the whole top of the window, level with the window buttons.
- The sidebar and the tabs of the light theme are frosted, letting the desktop tint through.

### Fixed
- The buttons of the top edge no longer overlap.
- Panels and buttons keep their colours when the window loses focus.
- No slivers in the corners of the window.
- View > Appearance chooses Match System, Light, Dark or Clear; Clear is the default.
- Programs in a tab can ask whether the background is light and are told when it changes, so agents set to follow the terminal switch with the window.

## [0.2.0] - 2026-12-23

### Added
- Captions on hover for the buttons of the top edge.
- A switch in the top right corner keeps the screen on and the Mac awake while an agent works.

## [0.1.0] - 2026-12-23

### Added
- Projects in the sidebar, tabs of all folders, ⌘1–9, restored after a restart.
- Claude Code, Codex and OpenCode are noticed in a tab; their marks show working, needs you and done.
- Notifications and a Dock badge.
- Plan limits of the three agents in the sidebar.
- ⌘-click on links and file paths.
- A colour palette for the dark window, and a demo mode with invented data for screenshots.
