# Third-Party Notices

Foreloop's original source code is licensed under the MIT License (see `LICENSE`). This file records third-party software, fonts, meshes, and assets bundled with or linked by Foreloop. Each component remains subject to its own licence and copyright notices.

## Swift Package Dependencies

### libghostty-spm and Ghostty
- **Repository:** https://github.com/Lakr233/libghostty-spm
- **Upstream terminal core:** https://github.com/ghostty-org/ghostty
- **Pinned version / revision:** `2.2.2026113001` (`258187b35ae1c971bb443f4e94eebf2b71f898bf`)
- **Binary artifact:** `GhosttyKit.xcframework.zip` (`upstream.4344d66ff2b8`, SHA-256 `113a9d384005f5c6e9ab36e6cda1994ea98d28d3fb0712153b11584156f16ada`)
- **Licence:** MIT License (Copyright (c) 2026 @Lakr233; upstream Ghostty Copyright (c) Mitchell Hashimoto and Ghostty contributors)
- **Supply-chain note:** `libghostty-spm` fetches a prebuilt XCFramework binary from its GitHub release pinned by SHA-256 checksum in `Package.swift`.

### DisplayLink
- **Repository:** https://github.com/Lakr233/DisplayLink
- **Pinned version / revision:** `3.0.1` (`41bea2661e04bebcb1c4f15fc0b6197850100fdd`)
- **Licence:** MIT License (Copyright (c) 2024 Lakr Aream)

## Bundled Fonts

### JetBrains Mono
- **Source:** https://github.com/JetBrains/JetBrainsMono
- **Files:** `pilot/Sources/ForeloopPilot/Resources/Fonts/JetBrainsMono-{Regular,Bold,Italic,BoldItalic}.ttf`
- **Licence:** SIL Open Font License, Version 1.1 (Copyright 2020 The JetBrains Mono Project Authors). Full text is bundled in `JetBrainsMono-OFL.txt`.

### IBM 3270 Font (`3270-Regular.otf`)
- **Source:** https://github.com/rbanffy/3270font
- **File:** `pilot/Sources/ForeloopPilot/Resources/Fonts/3270-Regular.otf`
- **Licence:** BSD 3-Clause License (Copyright 2022 The 3270font Authors: Ricardo Banffy, Paul Mattes, Don Russell, Dick Altenbern, Jeff Sparkes, Georgia Tech Research Corporation). Full text is bundled in `3270-LICENSE.txt`.
- **Additional glyph notices preserved from upstream `3270-LICENSE.txt`:** The Debian Logo glyph is Copyright (c) 1999 Software in the Public Interest, Inc., dual-licensed under LGPL v3+ or CC-BY-SA 3.0 Unported; the Ubuntu logo and Circle of Friends symbol are registered trademarks of Canonical Ltd.

## Bundled 3D Face Mesh

### MediaPipe Canonical Face Model (`canonical_face_model.obj`)
- **Source:** https://github.com/google-ai-edge/mediapipe
- **File:** `pilot/Sources/ForeloopPilot/Resources/Faces/canonical_face_model.obj`
- **Licence:** Apache License, Version 2.0 (Google LLC). Full text is bundled in `MediaPipe-LICENSE.txt`.

## Provider Marks

Single-colour template marks used to identify installed AI agent CLIs live in `pilot/Sources/ForeloopPilot/Resources/Marks/`. Sources, licences (including Simple Icons CC0-1.0 and OpenClaw MIT derivations), and brand guidelines are recorded in `pilot/Sources/ForeloopPilot/Resources/Marks/SOURCES.md`. All third-party marks remain the property of their respective owners; see `TRADEMARKS.md`.
