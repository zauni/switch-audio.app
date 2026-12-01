# Research: project tooling for the Swift menu bar app

Question ([02-project-tooling.md](../02-project-tooling.md)): which project setup should a small macOS 15+, Swift 6 menu bar app use? It has to be easy for a Swift beginner, be what professional Mac developers use, and build and test from the command line for agents. The candidates are a plain Xcode project, SwiftPM only plus a bundling script, or a generator (XcodeGen or Tuist).

Researched 2026-12-01.

> **About the sources:** developer.apple.com was blocked by the sandbox firewall (approval pending) during this research. Apple pages marked *(not fetched)* are cited from search-result excerpts only. Every other claim was checked against source code or docs in the tool's own repository, at the commits listed at the end.

## Recommendation

**Use a plain Xcode project created by Xcode's macOS App template and commit it.** Use buildable (folder-synchronised) folders, a single app target and a single unit-test target. Add KeyboardShortcuts through Xcode's package UI. Agents build and test with `xcodebuild`.

- Do **not** use SwiftPM only. SwiftPM has no app product type, so the bundling script would have to rebuild what Xcode already does: the Info.plist, compiling the asset catalog, signing with hardened runtime, and placing KeyboardShortcuts' resource bundle. That last one is the main trap (§2).
- Do **not** use a generator. XcodeGen and Tuist solve merge conflicts in big, modular, multi-person projects. Buildable folders (Xcode 16) and the JSON `.xcproj` format (Xcode 27.2) now cover that for a solo developer. A generator only adds a tool to install and a second "source of truth" to learn (§3, §4).

## 1. Plain Xcode project

All the requirements are ordinary build settings in the open-source build engine that Xcode and `xcodebuild` use ([swift-build](https://github.com/swiftlang/swift-build)):

| Need | Setting / mechanism | Source |
|---|---|---|
| No Dock icon | `INFOPLIST_KEY_LSUIElement = YES` (with `GENERATE_INFOPLIST_FILE = YES`, so no Info.plist file is needed) | swift-build `CoreBuildSystem.xcspec`, line ~4112: *"When `GENERATE_INFOPLIST_FILE` is enabled, sets the value of the LSUIElement key in the Info.plist"*. `InfoPlistProcessorTaskAction.swift` marks it `.supportedOnlyOn(["macOS"])` |
| Hardened runtime | `ENABLE_HARDENED_RUNTIME = YES` (default `NO`, category "App Sandbox & Hardened Runtime") | swift-build `CoreBuildSystem.xcspec`, line ~2254 |
| Bundle id | `PRODUCT_BUNDLE_IDENTIFIER = com.mzaunseder.switch-audio` | standard setting |
| Apple Development signing | `CODE_SIGN_STYLE = Automatic`, `DEVELOPMENT_TEAM = <team id>`. `xcodebuild` signs with the "Apple Development" certificate in the login keychain | standard Xcode setting (Apple's signing docs could not be reached from the sandbox) |
| Template PNG icons | `Assets.xcassets` image set with "Render As: Template Image" in the app target. Compiled into `Assets.car` and loaded with `NSImage(named:)` | built into Xcode |
| KeyboardShortcuts | File > Add Package Dependencies…, URL `https://github.com/sindresorhus/KeyboardShortcuts`. This is the README's documented install path | [KeyboardShortcuts readme](https://github.com/sindresorhus/KeyboardShortcuts#install) |
| Unit tests | "Include Tests" in the template creates a test target that is wired into the scheme | built into Xcode |

CLI commands for agents (a shared scheme must be committed in `xcshareddata/xcschemes`):

```sh
xcodebuild -project SwitchAudio.xcodeproj -scheme SwitchAudio -destination 'platform=macOS' build
xcodebuild -project SwitchAudio.xcodeproj -scheme SwitchAudio -destination 'platform=macOS' test
```

`swift build` and `swift test` do **not** work against an `.xcodeproj`. In this setup `xcodebuild` is the only CLI entry point. The full Xcode app is required, not just the Command Line Tools.

Beginner and professional fit: this is the layout every Apple tutorial, sample and WWDC session uses. Sindre Sorhus's own apps, which use KeyboardShortcuts, are Xcode projects (the readme tells users to add the package through "the Swift Package Manager tab in Xcode").

## 2. SwiftPM only plus a bundling script

The case against this option is what the script would have to reproduce by hand:

- **No app bundle product.** SwiftPM products are `.executable`, `.library` and `.plugin` ([SwiftPM docs](https://github.com/swiftlang/swift-package-manager/tree/main/Sources/PackageManagerDocs/Documentation.docc)). The script must build `SwitchAudio.app/Contents/{MacOS,Resources,Info.plist}` itself, write `LSUIElement` and the bundle id into a hand-written plist, then run `codesign --options runtime --sign "Apple Development: …"`.
- **Asset catalog.** SwiftPM 6.4 (Swift Build is now the default) applies "the same set of resource rules as `xcodebuild` when a package contains resource types like asset catalogs" ([SwiftPM 6.4 release notes](https://github.com/swiftlang/swift-package-manager/blob/main/Sources/PackageManagerDocs/Documentation.docc/ReleaseNotes/6.4.md)). That output goes into a *package resource bundle*, though, not the app's `Contents/Resources/Assets.car`. You still have to copy it or call `actool` yourself.
- **KeyboardShortcuts resource bundle (the trap).** KeyboardShortcuts declares `defaultLocalization: "en"` and ships `Localization/*.lproj` ([Package.swift](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Package.swift)), so SwiftPM generates a `Bundle.module` accessor for it. In SwiftPM's native build system that accessor looks in `Bundle.main.bundleURL.appendingPathComponent("<name>.bundle")` (the `.app` root, not `Contents/Resources`). It then falls back to the absolute `.build` path, and otherwise calls `fatalError("could not load resource bundle…")` ([SwiftModuleBuildDescription.swift `generateResourceAccessor`](https://github.com/swiftlang/swift-package-manager/blob/main/Sources/Build/BuildDescription/SwiftModuleBuildDescription.swift)). A hand-made bundle therefore either crashes on a machine without `.build`, or needs files at the bundle root, which codesign treats as unsealed content. I did not check whether Swift Build's accessor resolves the path differently. Xcode handles all of this automatically.
- Upside: `swift build` and `swift test` work with no Xcode project. That is not enough to make up for the above, and the template-plus-`xcodebuild` route needs no custom script.

## 3. Generators: XcodeGen and Tuist

- **XcodeGen 2.49.0** (2026-11-25) is a YAML spec. It covers everything needed (`info:`, `entitlements:`, `packages:`, `settings:`, and the `syncedFolder` source type for Xcode 16 buildable folders, *"Can be used starting from projectFormat `xcode16_0`"*) ([ProjectSpec.md](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md)). Support for the Xcode 27.2 JSON format is **experimental** (`options.projectFileFormat: xcproj`, [CHANGELOG 2.48.0](https://github.com/yonaskolb/XcodeGen/blob/master/CHANGELOG.md)). Costs: `brew install xcodegen`, an extra `xcodegen generate` step before every agent build, and a YAML dialect that a Swift beginner will not find in Apple's docs.
- **Tuist** pitches itself at scale: *"As Xcode projects grow, organizations may face a decline in productivity… modularizing the codebase"* ([Tuist docs: projects.md](https://github.com/tuist/tuist/blob/main/server/priv/docs/en/guides/features/projects.md)). It brings its own Swift DSL (`Project.swift`), CLI and server features. All of that is overkill for one app target and one test target.
- Both exist mainly to remove `.pbxproj` merge conflicts. For a solo developer on Xcode 16+ that problem is already largely gone (§4).

## 4. Merge pain of a committed project file for a solo developer

- **Before Xcode 16:** every added, removed or renamed file edited `project.pbxproj` (UUID-keyed groups and build-file entries), which caused the well-known conflicts. Tuist's blog describes the mechanism: [Strategies to avoid merge conflicts in Xcode Projects](https://tuist.dev/blog/2025/03/21/git-conflicts).
- **Xcode 16 buildable folders** (`PBXFileSystemSynchronizedRootGroup`, objectVersion 77, the default for new projects): the project file references the *directory*, and Xcode reads its contents from disk. Adding, removing or moving a file no longer changes the project file. Only exceptions, such as excluding a file from a target, are recorded ([Apple Developer Forums thread](https://developer.apple.com/forums/thread/789705) *(not fetched)*, [XcodeGen `syncedFolder`](https://github.com/yonaskolb/XcodeGen/blob/master/Docs/ProjectSpec.md)). The documented downside is that files cannot be reordered manually in the navigator.
- **Xcode 27.2 JSON `.xcproj`:** *"In Xcode 27.2 and later, the default project configuration file is a smaller, hierarchical, self-describing JSON file with a `.xcproj` extension"*. Existing projects switch under File inspector › Project Document › Project Format ([Apple: Updating your Xcode project configuration file format](https://developer.apple.com/documentation/xcode/updating-your-xcode-project-configuration-file-format) *(not fetched)*). Apple publishes a Swift library for reading and writing it ([apple/xcode-project-format](https://github.com/apple/xcode-project-format)), which also makes the file easy for agents to read and diff. Caveat: it requires Xcode 27+, and third-party tools (fastlane, generators) are still catching up.
- **Net for this repo:** one developer, about 10 source files, one app target and one test target. After project creation the project file changes only when a setting changes, so in practice merge pain is close to zero. Agents should add files on disk under the synced folder and never hand-edit the project file.

## 5. Concrete setup

1. Xcode › New Project › macOS › App, with SwiftUI, Swift and "Include Tests" checked. Name it `SwitchAudio`, use org id `com.mzaunseder`, then set the bundle id to `com.mzaunseder.switch-audio`.
2. Target settings: macOS deployment target 15.0, Swift Language Version 6, `ENABLE_HARDENED_RUNTIME = YES`, `INFOPLIST_KEY_LSUIElement = YES`, signing Automatic with the owner's team.
3. Add the KeyboardShortcuts package. Commit `Package.resolved` (inside `project.xcworkspace/xcshareddata/swiftpm/`).
4. If on Xcode 27.2+, keep the JSON `.xcproj` default. Otherwise use the default format, which already has buildable folders.
5. Mark the scheme as Shared and commit it. Add `DerivedData/`, `*.xcuserstate` and `xcuserdata/` to `.gitignore`.
6. Document the two `xcodebuild` commands from §1 for agents.

## Sources checked (repo commits)

- swift-build `6d00b6bbeb794a27ecc11990d3e85c01f1c14bb8`: `Sources/SWBCore/Specs/CoreBuildSystem.xcspec`, `Sources/SWBTaskExecution/TaskActions/InfoPlistProcessorTaskAction.swift`
- swift-package-manager `7c5de7d3cd08bdb57884fa113661b961e877c91b`: `Documentation.docc/ReleaseNotes/{5.3,6.4}.md`, `SwiftBuildPreview.md`, `Sources/Build/BuildDescription/SwiftModuleBuildDescription.swift`
- sindresorhus/KeyboardShortcuts `main` (v3.1.0): `readme.md`, `Package.swift`
- yonaskolb/XcodeGen `master` (2.49.0): `Docs/ProjectSpec.md`, `CHANGELOG.md`
- tuist/tuist `main`: `server/priv/docs/en/guides/features/projects.md`
- apple/xcode-project-format `main`: `README.md`
