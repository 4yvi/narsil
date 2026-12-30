# Contributing

Thanks for helping! Bug reports, ideas and pull requests are welcome, above all about Codex and OpenCode.

## Setup

Requires macOS 26+ and Xcode 26+.

```sh
scripts/build-native.sh # the libraries for GigaAM and GigaEdge, optional, needs cmake; then once: swift build --manifest-cache none
swift build
swift test
swiftlint
scripts/package.sh      # dist/Narsil.app
```

Use a throwaway data folder, so that your own list of projects stays untouched:

```sh
CONSOLE_HOME=$(mktemp -d) dist/Narsil.app/Contents/MacOS/Console
```

## Guidelines

- Projects, tabs, agent reports and limits live in `Sources/ConsoleCore`, without UI code, and are covered by tests. So is `Sources/SpeechCore`, which the app shares with its helpers.
- A new agent is a case of `Agent`, a mark in `AgentIcons.swift` and its hooks or plugin in `scripts/install-hooks.py`, see [docs/architecture.md](docs/architecture.md).
- Never change a user's agent settings from the app itself; only the install script does, with a copy first.
- Never log terminal output, prompts or keys. Use only invented data in tests and screenshots.
- Follow [Conventional Commits](https://www.conventionalcommits.org/) and update `CHANGELOG.md` under *Unreleased*.

By contributing you agree that your contributions are licensed under the MIT License.
