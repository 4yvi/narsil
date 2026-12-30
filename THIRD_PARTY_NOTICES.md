# Third-party notices

| Component | Used for | License |
| --- | --- | --- |
| [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), Miguel de Icaza and contributors | the terminal | MIT, [LICENSES/SwiftTerm-MIT.txt](LICENSES/SwiftTerm-MIT.txt) |
| [Vibe Notch](https://github.com/farouqaldori/vibe-notch), farouqaldori | the Claude Code crab, spinner and pixel marks | Apache-2.0, [LICENSES/VibeNotch-Apache-2.0.txt](LICENSES/VibeNotch-Apache-2.0.txt) |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) 1.32.0, Microsoft | running GigaAM, as a library in the app | MIT, [LICENSES/onnxruntime-MIT.txt](LICENSES/onnxruntime-MIT.txt); what it contains: [LICENSES/onnxruntime-ThirdPartyNotices.txt](LICENSES/onnxruntime-ThirdPartyNotices.txt) |
| [onnx-asr](https://github.com/istupakov/onnx-asr), Ilya Stupakov | `gigaam_v4.onnx`, which turns sound into features | MIT, [LICENSES/onnx-asr-MIT.txt](LICENSES/onnx-asr-MIT.txt) |

The model of GigaAM is not part of this repository or the app. It is downloaded from huggingface.co at the first dictation with it:

| Model | Used for | License |
| --- | --- | --- |
| [GigaAM v4](https://huggingface.co/istupakov/gigaam-v4-onnx), Giga ([original](https://huggingface.co/ai-sage/GigaAM-v4)), converted to ONNX by Ilya Stupakov | speech to text | MIT, [LICENSES/GigaAM-MIT.txt](LICENSES/GigaAM-MIT.txt) |
| [Silero VAD](https://huggingface.co/istupakov/silero-vad-onnx), Silero Team, as ONNX | finding speech | MIT, [LICENSES/silero-vad-MIT.txt](LICENSES/silero-vad-MIT.txt) |

`Sources/Console/AgentIcons.swift` is adapted from Vibe Notch. Changed here: drawn on a shared timeline instead of one timer per view, collected into one file, coloured by agent, and marks for Codex and OpenCode added.

Claude, Claude Code, Codex and OpenCode are names and marks of their owners. Narsil is not affiliated with or endorsed by Anthropic, OpenAI or the OpenCode project. The icons of the agents are drawings made for this app.
