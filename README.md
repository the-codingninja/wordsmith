# Wordsmith

Local-first, real-time text correction for Mac. Wordsmith monitors what you type and suggests fixes as you go — like Grammarly, but entirely on-device. No cloud, no subscriptions, no data leaves your Mac.

Powered by [SmolLM2-1.7B-Instruct](https://huggingface.co/Irfanuruchi/SmolLM2-1.7B-Instruct-MLX-4bit) running locally via Apple's [MLX](https://github.com/ml-explore/mlx-swift) framework. The model downloads automatically on first launch (~900 MB).

## Prerequisites

- macOS 14 (Sonoma) or later
- Apple Silicon (M1 or newer)

## Install

### Download (recommended)

Grab the latest `Wordsmith-x.x.x-arm64.zip` from [Releases](https://github.com/the-codingninja/wordsmith/releases), unzip, and drag **Wordsmith.app** to your Applications folder. The AI model is bundled — no additional downloads needed.

### Build from source

```bash
# Build .app with bundled model (~1 GB)
./scripts/build-app.sh --release --bundle-model

# Or build without model (downloads on first launch)
./scripts/build-app.sh --release

# Install
cp -r build/Wordsmith.app /Applications/
```

You can also use `swift build && swift run` for development, or `open Package.swift` to work in Xcode.

## Setup

1. Launch Wordsmith — it appears in your menu bar
2. Grant Accessibility permission when prompted (required to read text fields)
3. Wait for the model to finish downloading on first launch
4. Start typing in any app — Wordsmith monitors text fields automatically

## How It Works

Wordsmith watches the text field you're typing in. When you pause or paste text, it runs the local model to check your writing and shows a small indicator near the text field if it finds improvements. Hover over the indicator to see the suggestion and accept or dismiss it.

### Status Indicators

- **Menu bar icon** changes color to reflect current state (gray = off, default = watching, green = suggestions available)
- **Status bubble** appears near the text field: "Checking...", "Looks good", or "Fixes available"
- **Suggestion pill** shows near the field when fixes are found — hover to expand and review

### Default Styles

The default style determines how Wordsmith rewrites your text. Change it from the menu bar or Settings:

| Style | What it does |
|-------|-------------|
| Default | Fixes grammar, spelling, and punctuation with minimal changes |
| Professional | Rewrites text to be cleaner, concise, and workplace-ready |
| Casual | Makes text sound relaxed, warm, and conversational |
| Shorten | Reduces word count while preserving meaning |

## Architecture

```
TextMonitor → RealtimeCoordinator → RephraseService → SuggestionCard → TextReplacer
                                          │
                                    ModelManager
                                  (MLX Swift, on-device)
```

- **Monitoring**: `TextMonitor` polls the focused text element via macOS Accessibility APIs. `TextChangeDetector` tracks changes. `RealtimeCoordinator` orchestrates the full pipeline.
- **Inference**: `ModelManager` downloads and loads the MLX model. `MLXInferenceEngine` runs inference. `Prompts` defines system prompts for each style.
- **Accessibility**: `AccessibilityBridge` wraps AXUIElement APIs. `TextReplacer` writes corrected text back (AX API with Cmd+V fallback).
- **UI**: `SuggestionCard` shows a two-stage indicator (pill → hover card). `StatusBubble` shows processing state near the text field. `MenuBarView` builds the status menu.

## Troubleshooting

- **"Model is not loaded yet"** — The model is still downloading or failed to load. Check the menu bar for progress, or retry from Settings > Model.
- **"Enable Accessibility in System Settings"** — Open System Settings > Privacy & Security > Accessibility and enable Wordsmith.
- **Text not replaced** — Some apps don't support accessibility text replacement. The corrected text will be copied to your clipboard.
- **Suggestions not appearing** — Make sure the model is loaded (green checkmark in menu bar) and monitoring is active.

## License

MIT
