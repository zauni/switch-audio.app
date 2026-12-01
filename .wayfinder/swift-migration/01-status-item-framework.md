---
title: Status Item framework — SwiftUI MenuBarExtra or AppKit NSStatusItem?
labels: [wayfinder:prototype]
status: closed
assignee: zauni
blocked_by: []
---

## Question

Which framework builds the Status Item: SwiftUI `MenuBarExtra` or AppKit `NSStatusItem` + `NSMenu`?

The prototype must show, side by side for macOS 15+:
- swapping between four **template** PNG icons at runtime
- menu items with icons whose label and icon change at runtime ("Stummschalten" ↔ "Aktivieren")
- a disabled info line with dynamic text
- menu key equivalents shown (⌘⇧N, ⌘⇧M) and a Quit item
- no window and no Dock icon (`LSUIElement`)

Include a short pros/cons table: code size, how idiomatic it is for learning Swift, any gaps in what each can do. The human picks after reacting to it.

## Assets

- Prototype: [prototypes/status-item/](prototypes/status-item/). `PROTOTYPE-appkit.swift` and `PROTOTYPE-swiftui.swift` share the same fake state, and each runs from the repo root with `swift <file>`.

## Resolution

**AppKit `NSStatusItem` + `NSMenu`.** When the owner ran the prototype on their Mac, SwiftUI `MenuBarExtra` did **not render the icons inside menu items**. That breaks parity ("Audio-Gerät wechseln" and the Stummschalten/Aktivieren icons). AppKit supports every parity feature directly, and it gives full control over the status item, which helps the future roadmap (a custom view for battery or a level meter). Accepted trade-off: the code is imperative, so every state change has to call a render step. The architecture ticket should keep that render step to a single place.

Prototype (throwaway, not to be merged into the app): [prototypes/status-item/](prototypes/status-item/)
