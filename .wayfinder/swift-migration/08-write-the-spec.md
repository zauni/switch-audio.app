---
title: Write the migration spec — assemble the decisions into one hand-off document
labels: [wayfinder:task]
status: closed
assignee: zauni
blocked_by: [01-status-item-framework.md, 02-project-tooling.md, 03-coreaudio-in-swift.md, 04-keyboardshortcuts-fit.md, 05-app-architecture.md, 06-repo-layout-cutover.md, 07-tinyjs-alternative.md]
---

## Question

Write `docs/swift-migration-spec.md`: the single document an implementing session builds from. It assembles the resolutions of every closed ticket on this map. It adds no new decisions; if a gap turns up, stop and raise a ticket. The owner reviews it before the map closes.

It covers:
- the goal and the scope, including the polish list and what is out of scope
- tooling and project setup
- modules, the `AudioHardware` interface, the `AudioSwitcher` interface, and behaviour rules
- the CoreAudio API notes and pitfalls
- hotkeys and the menu (strings, icons, key equivalents)
- the unit-test list
- the repo layout, the branch, the cutover gate (parity checklist), the deletion list, assets, `.gitignore` and the README

It links `GLOSSARY.md` and the research notes; copy over only the facts the build needs, since `.wayfinder/` is deleted after the merge.

Also decide with the owner whether ADR `docs/adr/0001-native-swift.md` is written: moving off Tauri is hard to reverse, would surprise a later reader, and was a real trade-off (tinyjs was rejected).

## Resolution

Written as [docs/swift-migration-spec.md](../../docs/swift-migration-spec.md) and reviewed by the owner. Three gaps were settled during the review:
- ⇧⌘M with no mute control **beeps** (test 6 expects one beep).
- If a press fires twice while the menu is open, the fallback is to pause the KeyboardShortcuts listeners from `menuWillOpen` until `menuDidClose` and keep the menu key equivalents for display.
- The ADR is written: [docs/adr/0001-native-swift.md](../../docs/adr/0001-native-swift.md).
