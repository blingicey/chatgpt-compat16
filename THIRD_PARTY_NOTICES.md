# Licence and third-party notices

This project is free software: you can redistribute it and/or modify it under the terms of the
GNU General Public License, version 3, as published by the Free Software Foundation. See [LICENSE](LICENSE).
It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied
warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.

Copyright (C) 2026 the chatgpt-compat16 authors.

Not affiliated with Apple or any app developer. App names belong to their owners. This repository holds no
app binaries and no Apple binaries.

Some files come from other projects under their own terms:

| Part | From | Licence |
| --- | --- | --- |
| `vendor/Observation/` | [Swift](https://github.com/swiftlang/swift), modified | Apache 2.0 with Runtime Library Exception, <https://swift.org/LICENSE.txt> |
| `vendor/Synchronization/` | [Swift](https://github.com/swiftlang/swift) (Synchronization, from Swift Atomics), modified | same |
| `tools/url_parts.swift` (offline URL cases) | [Encore-Lite tests/mobile/URLParts.swift](https://github.com/px86-dev/Encore-Lite/blob/af53e2a/tests/mobile/URLParts.swift), modified | GPL-3.0 |
| `shim/Search16.swift` and `shim/Sheet16.swift` | px86-dev/Encore-Lite `shims/subviews/Search.swift` and `shims/subviews/Older16.swift` at af53e2a, modified | GPL-3.0 |
| Files whose header says "Adapted from px86-dev/Encore-Lite" | [Encore-Lite](https://github.com/px86-dev/Encore-Lite), modified | GPL-3.0 |

Each file adapted from another project names its source, the commit it was taken from and what was changed
in a comment at its top. Files that Encore-Lite itself took from Swift keep their original Swift headers and
licence.

Files in `shim/` adapted from Encore-Lite (af53e2a): `ClaudeLocalAuth.m` (from `shims/mobile/LocalAuthPolicy.m`),
`URLParts16.swift` (from `shims/mobile/URL.swift`), `ClassNames16.c` (from `shims/missing/runtime/ClassNames.cpp`) and
the URL cases in `T_ClaudeGap.swift` (from `tests/mobile/URLParts.swift`).

From Encore-Lite at 45d16b3: `Redirect16.swift` (from `shims/mobile/AttributedSubstring.swift`, `SymbolImages.swift` and
`TaskLocals.swift`, and `shims/subviews/GesturePriority.swift` and `ModelBinding.swift`), `TaskLocals16.c` (from
`shims/mobile/TaskLocalValues.c`), `WeakReferences16.c` (from `shims/mobile/WeakReferences.c`), `StaticArrays16.c` (from
`shims/mobile/StaticArrays.c`), `Touch16.m` (from `shims/mobile/HostHitTest.m`, `ControlTaps.m` and `ImageAsset.m`),
`LayoutStart16.m` (from `shims/mobile/DataSourceInvalidation.m`),
`ListUpdates16.m` (from `shims/mobile/DiffableUpdates.m`), the kept traits in `Animation17.swift` (from
`shims/missing/swiftui/Styles.swift`), `tools/flatten_symbols.py` (after `shims/mobile/SymbolTransforms.m`), and the tests
`T_Redirect16.swift` and `T_LazySource16.m` (after `tests/mobile/SetAttributes.swift`, `tests/runtime/StaticArrays.swift`
and `tests/uikit/LazyDataSource.m`).
