# Third-party notices

| Component | Used for | License |
| --- | --- | --- |
| [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), Miguel de Icaza and contributors | the terminal | MIT, [LICENSES/SwiftTerm-MIT.txt](LICENSES/SwiftTerm-MIT.txt) |
| [Vibe Notch](https://github.com/farouqaldori/vibe-notch), farouqaldori | the Claude Code crab, spinner and pixel marks | Apache-2.0, [LICENSES/VibeNotch-Apache-2.0.txt](LICENSES/VibeNotch-Apache-2.0.txt) |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) 1.32.0, Microsoft | running GigaAM, as a library in the app | MIT, [LICENSES/onnxruntime-MIT.txt](LICENSES/onnxruntime-MIT.txt); what it contains: [LICENSES/onnxruntime-ThirdPartyNotices.txt](LICENSES/onnxruntime-ThirdPartyNotices.txt) |
| [onnx-asr](https://github.com/istupakov/onnx-asr), Ilya Stupakov | `gigaam_v4.onnx`, which turns sound into features | MIT, [LICENSES/onnx-asr-MIT.txt](LICENSES/onnx-asr-MIT.txt) |
| [audio.cpp](https://github.com/0xShug0/audio.cpp) 0.9.9, ShugoAI | running GigaEdge, as a library in the app, built from the source without changes | Apache-2.0, [LICENSES/audio.cpp-Apache-2.0.txt](LICENSES/audio.cpp-Apache-2.0.txt); what it contains (ggml, llamafile, YaRN, PocketFFT, cJSON, libyaml, utf8proc): [LICENSES/audio.cpp-ThirdPartyNotices.txt](LICENSES/audio.cpp-ThirdPartyNotices.txt) |
| [GigaEdge SDK](https://github.com/salute-developers/giga-edge-sdk), Giga | preparing Russian text for the voice, as a part of audio.cpp | MIT, [LICENSES/GigaEdge-MIT.txt](LICENSES/GigaEdge-MIT.txt) |

The models are not part of this repository or the app. They are downloaded from huggingface.co: GigaAM at the first dictation with it, GigaEdge when one of its voices is chosen.

| Model | Used for | License |
| --- | --- | --- |
| [GigaAM v4](https://huggingface.co/istupakov/gigaam-v4-onnx), Giga ([original](https://huggingface.co/ai-sage/GigaAM-v4)), converted to ONNX by Ilya Stupakov | speech to text | MIT, [LICENSES/GigaAM-MIT.txt](LICENSES/GigaAM-MIT.txt) |
| [Silero VAD](https://huggingface.co/istupakov/silero-vad-onnx), Silero Team, as ONNX | finding speech | MIT, [LICENSES/silero-vad-MIT.txt](LICENSES/silero-vad-MIT.txt) |
| [GigaEdge TTS](https://huggingface.co/amx-community/GigaEdge-TTS-GGUF), Giga ([original](https://huggingface.co/ai-sage/GigaEdge-Models)), converted to GGUF by amx-community | text to speech | MIT, [LICENSES/GigaEdge-MIT.txt](LICENSES/GigaEdge-MIT.txt); its parts are listed below |

The file of GigaEdge TTS also holds, with their notices and licenses inside of it and [beside it](https://huggingface.co/amx-community/GigaEdge-TTS-GGUF/tree/9634bebc71f9471d163896734f2fe722ddd57bb3): the first layer of [ruBert-base](https://huggingface.co/ai-forever/ruBert-base) (Apache-2.0), the stress and homograph data and models of [RUAccent](https://github.com/Den4ikAI/ruaccent), Denis Petrov (MIT), the homograph model of [Silero Stress](https://github.com/snakers4/silero-stress), Silero Team (MIT), and pronunciation rules learned from the [CMU Pronouncing Dictionary](https://github.com/cmusphinx/cmudict) (BSD-style) with names from Wikidata (CC0 1.0). The dictionaries of the original under CC BY-SA are not in it.

`Sources/Console/AgentIcons.swift` is adapted from Vibe Notch. Changed here: drawn on a shared timeline instead of one timer per view, collected into one file, coloured by agent, and marks for Codex and OpenCode added.

Claude, Claude Code, Codex and OpenCode are names and marks of their owners. Narsil is not affiliated with or endorsed by Anthropic, OpenAI or the OpenCode project. The icons of the agents are drawings made for this app.
