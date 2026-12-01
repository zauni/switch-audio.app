---
title: Repo layout and cutover — where the Swift app lives and when Tauri goes
labels: [wayfinder:grilling]
status: closed
assignee: zauni
blocked_by: [02-project-tooling.md]
---

## Question

Where does the Swift project sit in the repo: the root or a subfolder? How long do the Tauri and Swift apps live side by side? What is the parity check that triggers deleting `src/`, `src-tauri/`, `package.json` and the rest? What happens to the README, `.vscode`, `.gitignore`, and the existing PNG assets?

## Resolution

- **Layout:** the Xcode project goes at the repo root in Xcode's default layout: `SwitchAudio.xcodeproj`, `SwitchAudio/` (sources and `Assets.xcassets`) and `SwitchAudioTests/`.
- **Coexistence:** all the work happens on a `swift-migration` branch. Tauri stays untouched until the branch's **final commit**, which deletes it before the merge. `main` keeps a working Tauri app until then. The two apps can't run at the same time because they share the bundle id and the hotkeys.
- **Cutover gate:**
  1. The 7 unit tests pass with `xcodebuild test`.
  2. A manual parity checklist passes on the owner's Mac with the Headset connected:
     - icon in every state, including Other
     - every menu item and its label
     - ⇧⌘N and ⇧⌘M with the menu closed and with it open
     - muting from the headset button updates the icon
     - Switch with the Headset unplugged beeps
     - no Dock icon

     The checklist lives in the spec.
- **Deleted at cutover:** `src/`, `src-tauri/`, `public/`, `dist/`, `node_modules/`, `index.html`, `package.json`, `bun.lock`, `tsconfig.json`, `tsconfig.node.json`, `vite.config.ts` and `.vscode/`.
- **Assets:** the 7 PNGs from `src-tauri/assets/` become template image sets in `Assets.xcassets`. `src-tauri/icons/icon.png` becomes the single 1024 px `AppIcon`; redesigning it stays out of scope.
- **`.gitignore`:** replaced with a standard Xcode one (`xcuserdata/`, `DerivedData/`, `.build/`, `*.xcuserstate`, `.DS_Store`).
- **README:** keeps the description, the todos, the long-term goals and the research notes. It gains a "Build" section (Xcode 26+, macOS 15+, `xcodebuild` commands). The done todos "Remove window" and "Remove unused stuff" are removed.
- **After the merge:** `GLOSSARY.md` stays, and `.wayfinder/swift-migration/` is deleted (git history keeps it).
