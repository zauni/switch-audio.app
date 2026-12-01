# tinyjs as an alternative to native Swift

The question: should this menu bar app (CoreAudio device switching and mute, tray, two global hotkeys) be rebuilt on **tinyjs** instead of native Swift (macOS 15+)? The owner is mainly a TypeScript developer. Parity features come from `src-tauri/src/audio_helper.rs`, `src-tauri/src/lib.rs`, `src/tray.ts` and `src/audio-helper.ts`. The Swift baseline is [coreaudio-in-swift.md](./coreaudio-in-swift.md).

Researched 2026-12-01.

> **About the sources:** `https://tinyjs.app/llms.txt` was **blocked by the sandbox firewall**. `curl` got `HTTP/1.1 403 Forbidden` with this body:
>
> ```
> Approval required for tinyjs.app:443.
>
> Review and respond with:
>   sbx policy approval ls
> ```
>
> **Update:** after the firewall change, [llms.txt](https://tinyjs.app/llms.txt) loaded (HTTP 200). I compared the live `docs/{tray,txiki,hotkeys,menus,backend,how-it-works,cli}.md` pages with the repo copies. The only differences are formatting: link suffixes, frontmatter and the tagline markup. The content is the same.
>
> Nothing here depends on the website. The site's `llms.txt` is generated at build time from the Markdown pages in the public repo ([`docs/.vitepress/llms.ts`][LLMS]). I read those pages directly from a clone of [tarwin/tinyjsapp][REPO] at commit `b2eff50` (2026-11-30, release v0.78.0), together with the launcher and CLI source. For the FFI layer I read [saghul/txiki.js][TXIKI] source and docs: tag `v26.11.0` (the version tinyjs ships) plus `main` at `f6108b3`. CoreAudio facts come from the macOS 15.5 SDK headers, the same mirror the Swift research used. Web search results (devclass.com and similar) were used only to find the repo. Claims marked **[unverified]** could not be run, because this research ran on Linux.

---

## TL;DR

- tinyjs is a **five-month-old, one-maintainer, pre-1.0** framework: v0.78.0, created 2026-07-12, about 1.5k stars, MIT. It is moving fast and has breaking changes. It runs a QuickJS backend (txiki.js) plus a native WebKit launcher. Tray, menus, hotkeys, `LSUIElement` and signing are all built in and fit this app well.
- **The FFI verdict:** the synchronous CoreAudio calls (`Get/Set/HasProperty`, structs by pointer, UInt32/array/CFString out-buffers, `AudioBufferList`) are **doable but fiddly**: medium difficulty, with no compiler checking and a crash on any mistake. **Property listeners are not usable.** txiki's `JSCallback` runs the JS function on whatever thread calls it, with no hand-off to the event loop. CoreAudio calls listeners on its own thread (or a dispatch queue the backend never drains), and there is no ObjC block support. Listeners would therefore need **polling** (about 300 ms) or a native sidecar helper. A sidecar brings back exactly the TS↔native plumbing the migration is meant to remove.
- **Recommendation: stay with Swift.** tinyjs gives the owner TypeScript for the roughly 100 lines of UI glue. In exchange the roughly 150 lines of CoreAudio become untyped, crash-prone FFI with polling, and the whole app rests on a very young dependency. Swift is the safer bet for this app.

---

## 1. What tinyjs is

| | Fact | Source |
|---|---|---|
| Architecture | Two processes. The **backend** is your JS/TS running on txiki.js. The **launcher** is a native program of about 2 MB that owns the window, menus, tray and the system WKWebView. They talk over a private Unix socket, one JSON line per message. | [how-it-works.md][HIW] |
| Engine | txiki.js 26.11.0: **QuickJS** (interpreter, no JIT), libuv, SQLite, WASM. It is not Node, so there is no `require`, `process`, `Buffer` or `node:*`. npm packages work in a TS backend (bundled with esbuild) if they don't need Node built-ins. | [txiki.md][TXMD] |
| .app bundle | `tinyjs build` → `dist/<title>.app`. The launcher is `Contents/MacOS/<name>` and spawns `Contents/MacOS/tjs`. App code is sealed as data in `Resources/app`. Sidecars go in `Contents/Helpers`. | [cli.js l.2901-2919][CLIJS], [cli.md#build][CLI] |
| Size | "~6 MB shipped". `--universal` adds about 6 MB. | [README][README], [cli.md][CLI] |
| Maturity | Repo created **2026-07-12**. 78 minor releases, latest **v0.78.0 on 2026-11-30**. 1,472 stars, 55 forks, 11 open issues (GitHub API, 2026-12-01). | GitHub API `repos/tarwin/tinyjsapp` |
| Maintenance | Very active, but **one-person**: 744 commits by `tarwin`, next contributor 23. | GitHub API `contributors` |
| Licence | MIT (tinyjs and txiki.js). | GitHub API |
| Community | A Discord ([README][README]). Twelve public GitHub repos mention tinyjs.app, all of them 0-7 stars and 1-3 months old. Two are tray apps (`RomAnoX/tinymousy`, `math4mad/tinysnap`). | GitHub search API |
| Underlying runtime | txiki.js: since 2019, 3.3k stars, MIT, active (pushed 2026-11-28). | GitHub API `repos/saghul/txiki.js` |
| Breaking churn | v0.77/0.78 moved to txiki 26.11.0, which **removed the FFI `Lib`/`CFunction`/`DlSymbol` API** ("importing a removed name stops the backend at startup"). | [CHANGELOG.md l.237][CHANGELOG] |

## 2. FFI: can it drive CoreAudio?

The FFI is txiki's `tjs:ffi` (libffi underneath), used from the backend only ([txiki.md][TXMD], [txiki FFI guide][FFI]).

### 2.1 Synchronous calls: yes

| Need | tjs:ffi feature | Verdict |
|---|---|---|
| Load CoreAudio / CoreFoundation | `dlopen('/System/Library/Frameworks/CoreAudio.framework/CoreAudio', {...})`. "A path opens that file" ([FFI guide, Naming a library][FFI]). | OK **[unverified on device]** |
| `AudioObjectPropertyAddress*` | `defineStruct([['mSelector','u32'],['mScope','u32'],['mElement','u32']])`. Pass `Struct.pack(...)` as a `'buffer'` arg ("Passing a struct by reference"). Layout is libffi's, so padding matches C. | OK |
| `Boolean AudioObjectHasProperty` | `returns: 'bool_u8'` ("C99 bool and ObjC BOOL"). | OK |
| `UInt32* ioDataSize`, `void* outData` | `'buffer'` args backed by a `Uint8Array` that C writes into. Read with `DataView`. | OK |
| Array of `AudioDeviceID` | `GetPropertyDataSize`, then a `Uint8Array(size)`, then a `Uint32Array` view. | OK |
| `CFStringRef` name | An 8-byte out-buffer → `BigUint64` → `createPointer(addr)` → `CFStringGetCString(ref, buf, len, kCFStringEncodingUTF8)` → `bufferToString` → `CFRelease(ref)`. The caller must release it ([AHB] l.280). `tjs:ffi` "never frees native memory for you" ([FFI guide, Freeing native memory][FFI]). | OK, manual |
| `AudioBufferList` (`'slay'`) | A variable-length struct. Read `mNumberBuffers` at offset 0. On 64-bit, `AudioBuffer` entries start at offset 8 with a 16-byte stride, and `mNumberChannels` is at +0 of each. Parse by hand with `DataView`, or use `defineStruct` plus `describe()` to confirm offsets. | OK, manual, easy to get wrong |
| Typed signatures | You write `args`/`returns` by hand. `dlopenCProto` can parse pasted C prototypes, but "the resulting signatures are opaque to TypeScript" ([FFI guide][FFI]). A wrong signature crashes the process: "A wrong type or a stale pointer can crash the process." | No safety net |

### 2.2 Property listeners: not usable

**`AudioObjectAddPropertyListener` (C function pointer).** `JSCallback` ([FFI guide, Callbacks][FFI]) produces a C function pointer. Its trampoline `js_ffi_closure_invoke` calls `JS_Call(ctx, …)` **directly on the calling thread** ([txiki `src/mod_ffi.c` l.1321-1358][MODFFI]). It has no queueing back to the libuv loop. The callback docs and tests only cover synchronous callbacks, which C calls during the FFI call. Searching `mod_ffi.c`, `stdlib/ffi/*.js` and the website docs finds no "threadsafe" option of the kind Deno or Bun offer. The only threading guidance is about passing *pointers* to Workers: "A valid pointer does not make the C API behind it safe to call from another thread" ([FFI guide, Passing pointers between threads][FFI]).

CoreAudio calls the listener proc asynchronously, later, on its notification thread or run loop. If that thread is not the tjs main thread, it enters the QuickJS runtime at the same moment as the libuv loop. QuickJS runtimes are single-threaded, so this is a data race that will eventually crash. **Not usable.**

**`AudioObjectAddPropertyListenerBlock` (ObjC block plus dispatch queue).** tjs:ffi has no ObjC block or runtime support. You would have to build a block literal (`isa = _NSConcreteGlobalBlock`, flags, invoke pointer, descriptor) by hand in a struct. Its invoke pointer would still be a `JSCallback`, so it has the same thread problem. Choosing `dispatch_get_main_queue()` does not help either. The tjs main thread runs `uv_run`, not `dispatch_main()` or a CFRunLoop, so blocks sent to the main queue are **never drained**. That last point is inferred from the architecture: the launcher owns AppKit, and the backend is a plain libuv process ([how-it-works.md][HIW]). **[unverified]**

**The HAL notification run loop problem, which also affects polling.** The SDK header says: *"In 10.6 and later, the HAL will use the process's run loop (as defined by CFRunLoopGetMain()) for [its system notification handlers]… If the value for this property is set to NULL, the HAL will return to its pre-10.6 behavior of creating and managing its own thread for notifications"* (`kAudioHardwarePropertyRunLoop`, [AudioHardwareDeprecated.h l.193-202][AHD]). The tjs main thread never runs its CFRunLoop. **Set `kAudioHardwarePropertyRunLoop` to NULL once at startup.** Without that, the HAL's internal state about default-device and mute changes may never update in the backend process, and even polling could read stale values. **[unverified]**: confirm on the Mac that polling sees changes made in System Settings.

### 2.3 What works: polling or a sidecar

1. **Polling (recommended if you choose tinyjs):** `setInterval` every 250-500 ms reads the default input ID and its mute state, compares them with the last values, and refreshes the tray on change. Each tick is two IPC-backed property reads, which is negligible. The downside is up to ½ s of icon lag, and the app is never idle.
2. **Native sidecar:** a small Swift or C CLI in `executables/` registers the listeners and prints a line on stdout per event. The backend reads it with `tjs.spawn` ([executables.md][EXE]). This works, but it brings back a second language and the IPC plumbing the migration exists to remove.

### 2.4 Sketch: get default input, read mute, "listen" by polling

`src/backend/coreaudio.ts`, untested and **[unverified]**: the signatures follow the SDK headers and the API names follow the FFI guide.

```ts
import { dlopen, defineStruct, createPointer, bufferToString } from 'tjs:ffi';

const cc = (s: string) => [...s].reduce((a, c) => ((a << 8) | c.charCodeAt(0)) >>> 0, 0);
const SYSTEM = 1;                                  // kAudioObjectSystemObject
const GLOBAL = cc('glob'), INPUT = cc('inpt'), MAIN = 0;

const Addr = defineStruct([['mSelector', 'u32'], ['mScope', 'u32'], ['mElement', 'u32']]);
const addr = (sel: string, scope = GLOBAL) => Addr.pack({ mSelector: cc(sel), mScope: scope, mElement: MAIN });

const ca = dlopen('/System/Library/Frameworks/CoreAudio.framework/CoreAudio', {
  AudioObjectHasProperty:        { args: ['u32', 'buffer'], returns: 'bool_u8' },
  AudioObjectGetPropertyDataSize:{ args: ['u32', 'buffer', 'u32', 'ptr', 'buffer'], returns: 'i32' },
  AudioObjectGetPropertyData:    { args: ['u32', 'buffer', 'u32', 'ptr', 'buffer', 'buffer'], returns: 'i32' },
  AudioObjectSetPropertyData:    { args: ['u32', 'buffer', 'u32', 'ptr', 'u32', 'buffer'], returns: 'i32' },
});
const cf = dlopen('/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation', {
  CFStringGetCString: { args: ['ptr', 'buffer', 'long', 'u32'], returns: 'bool_u8' },
  CFRelease:          { args: ['ptr'] },
});
const S = ca.symbols;

function getU32(obj: number, a: Uint8Array): number {
  const out = new Uint8Array(4), size = new Uint8Array(new Uint32Array([4]).buffer);
  const st = S.AudioObjectGetPropertyData(obj, a, 0, null, size, out);
  if (st !== 0) throw new Error(`OSStatus ${st}`);
  return new DataView(out.buffer).getUint32(0, true);
}

// Let the HAL use its own notification thread: the tjs main thread runs no CFRunLoop (see 2.2).
S.AudioObjectSetPropertyData(SYSTEM, addr('rnlp'), 0, null, 8, new Uint8Array(8));

export const defaultInput = () => getU32(SYSTEM, addr('dIn '));

export function isMuted(dev: number): boolean | null {
  const a = addr('mute', INPUT);
  return S.AudioObjectHasProperty(dev, a) ? getU32(dev, a) === 1 : null;
}

export function deviceName(dev: number): string {
  const out = new Uint8Array(8), size = new Uint8Array(new Uint32Array([8]).buffer);
  S.AudioObjectGetPropertyData(dev, addr('lnam'), 0, null, size, out);
  const ref = createPointer(new DataView(out.buffer).getBigUint64(0, true));
  const buf = new Uint8Array(256);
  cf.symbols.CFStringGetCString(ref, buf, buf.length, 0x08000100 /* UTF-8 */);
  cf.symbols.CFRelease(ref);                       // the caller owns the returned CFString
  return bufferToString(buf);
}

// Replaces both listeners plus the mute-listener re-registration in lib.rs.
export function watch(onChange: (dev: number, muted: boolean | null) => void, ms = 300) {
  let last = '';
  setInterval(() => {
    const dev = defaultInput(), muted = isMuted(dev), key = `${dev}:${muted}`;
    if (key !== last) { last = key; onChange(dev, muted); }
  }, ms);
}
```

Backend glue (`src/backend/main.ts`) using the documented tinyjs APIs:

```ts
export async function init(app) {
  await app.hotkey.register('toggle-device', 'cmd+shift+n');
  await app.hotkey.register('toggle-mute', 'cmd+shift+m');
  watch((dev, muted) => app.tray.set({ icon: iconFor(dev, muted), tooltip: 'Switch Audio', menu: menuFor(dev, muted) }));
}
export function onHotkey(id, app) { if (id === 'toggle-device') toggleDevice(); else toggleMute(); }
export function onTray(id, app) { if (id === 'quit') app.quit(); /* … */ }
```

**Size and difficulty estimate.** Full parity (device list with `'dev#'` and `'slay'` parsing, set default in/out, set mute, the toggle logic from `audio-helper.ts`, tray and hotkeys) comes to roughly **150-200 lines of TS for CoreAudio plus about 80 for tray and hotkeys**. That is about the same as Swift's ~150 + ~100. The *difficulty* is higher, though. Swift sees the real CoreAudio headers, so the compiler checks types, struct layout, constants (`kAudioHardwarePropertyDefaultInputDevice` instead of `cc('dIn ')`) and pointer handling. In tinyjs every signature and offset is typed in by hand, and a mistake is a segfault at runtime, not a compile error. Swift also gets real listeners (`AudioObjectAddPropertyListenerBlock` on `.main`); tinyjs gets polling.

## 3. Menu bar status item

| Parity need | tinyjs | Source |
|---|---|---|
| Status item with a PNG template icon | `app.tray.set({ icon: '/abs/path.png' })`. PNGs are template by default (`template: true`). An absolute path is needed, built from `paths().resources`. | [tray.md][TRAY] |
| Swap the icon at runtime | Call `set` again with the whole spec. "`set` redraws the icon each time." | [tray.md#set][TRAY] |
| Menu items with icons | Item `icon` (png, `sf:`, `emoji:`). Menu item PNGs get `setTemplate:YES` ([launcher-macos.cc l.1085][LAUNCH]). | [menus.md#icons][MENUS] |
| Dynamic text / disabled item | `app.menu.update(id, { label, enabled })` changes live tray items. `update` has **no `icon` field**, so a mute-icon swap means `tray.set` again. | [menus.md l.136-154][MENUS] |
| Key equivalents shown (⌘⇧N, ⌘⇧M) | The tray docs list item fields without `key`, but the tray menu uses the same `build_menu_into`, which sets `keyEquivalent` and modifier mask from `key` ([launcher-macos.cc l.1150-1172, 1615][LAUNCH]). It should work with `key: 'shift+n'`. **[unverified]** | source |
| Separator, Quit | `{ separator: true }`. Quit is your own item calling `app.quit()`. | [tray.md][TRAY] |
| No Dock icon | `"activation": "accessory"` in `tinyjs.json` writes `LSUIElement` ([cli.js l.3026-3030][CLIJS]). `"mainWindow": false` starts the app with no window or WebView at all. | [config.md l.158, l.212-214][CONFIG], [tray.md#menubar-app][TRAY] |

All of this is a good fit, and simpler than Tauri's version.

## 4. Global hotkeys

`app.hotkey.register('toggle-mute', 'cmd+shift+m')` plus the `onHotkey(id, app)` hook. "macOS: no permission is needed — registering a hotkey doesn't involve Accessibility." `register` resolves `false` if another app holds the combo ([hotkeys.md][HOTKEYS]). A full match.

## 5. Bundling, signing, hardened runtime, size

- `tinyjs build` signs ad hoc by default. Set `signIdentity` (or `TINYJS_SIGN_IDENTITY`) to a real identity, e.g. "Apple Development: …", and the build adds `--options runtime --timestamp`, signing inside-out: sidecars, then `tjs`, then the launcher, then the `.app` ([cli.js l.3154-3230][CLIJS]). `tinyjs notarize` exists ([cli.md#notarize][CLI]).
- Entitlements: "QuickJS interprets (no JIT/executable memory)… the only entitlements ever needed are the capture devices and location" ([cli.js l.3168-3172][CLIJS]). This app needs none, since it reads no microphone audio.
- **Risk [unverified]:** `JSCallback` uses `ffi_closure_alloc`, which needs executable trampolines under the hardened runtime. The polling design uses **no callbacks**, so this does not apply to it.
- Size: about 6 MB for the `.app` (launcher about 2 MB plus `tjs`). A Swift app of this kind is typically well under 1 MB **[unverified]**.

## 6. Testing, types, debugging

- **Types:** each project gets `tiny.d.ts` and `tjs.d.ts`, refreshed by `tinyjs update-project` ([cli.md l.46, l.219][CLI]). The backend can be `.ts`, bundled with esbuild ([backend.md][BACKEND]). FFI signatures are your own, and `dlopenCProto` output is untyped ([FFI guide][FFI]).
- **Tests:** txiki has `tjs test <dir>`, which runs every `test-*.js` as its own process ([txiki cli.md][TXCLI]), with `tjs:assert`. The pure toggle logic, which already exists in `audio-helper.ts`, could also be unit-tested with Vitest under Node, because it has no `tjs` dependency. Neither tinyjs nor txiki provides mocking or test infrastructure for FFI or the tray.
- **Debugging:** `TINYJS_DEBUG=1 tinyjs dev` prints every protocol line, and `console.log` from the backend goes to the terminal ([how-it-works.md][HIW], [api.md l.90][API]). Neither project documents a breakpoint debugger or inspector for the QuickJS backend. Only the page has the WebKit inspector, and this app would have no page. FFI crashes show up as a dead `tjs` process with no JS stack. Swift gets Xcode's debugger, LLDB and crash reports.

---

## Recommendation: Swift

**For this app and this owner, stay with the Swift plan.**

What tinyjs does well here: tray, menu, hotkeys, `LSUIElement` and signing are all a few declarative lines in TypeScript, the owner's language, and the toggle logic in `audio-helper.ts` ports almost verbatim.

Why it still loses:

1. **The core of the app is CoreAudio, and that is tinyjs's weakest point.** Every call becomes hand-typed FFI with manual struct offsets, CFString ownership and no compiler. Mistakes crash the app instead of failing to compile. In Swift the same code is checked against Apple's headers.
2. **No event-driven listeners.** The current app reacts to device and mute changes through listeners. In tinyjs that becomes polling, which must also be set up with `kAudioHardwarePropertyRunLoop = NULL` and checked on hardware, or a native sidecar, which reintroduces the plumbing being removed.
3. **Dependency risk.** The framework is five months old, pre-1.0 and has a single maintainer. It ships breaking changes in exactly the layer you would depend on (the FFI API was replaced in v0.77/0.78). A tiny personal app should depend on something that will still build in three years. AppKit and CoreAudio will.
4. **Debugging is weaker:** a backend with no debugger, and FFI segfaults with no stack trace.

**When tinyjs would make sense:** if an app's native work were covered by tinyjs's own APIs (files, notifications, AppleScript, hotkeys) and needed no FFI with asynchronous callbacks. This app is the opposite case.

**Main risks if the owner picks tinyjs anyway:** stale HAL state without the run-loop fix; a polling delay of up to 0.5 s; FFI segfaults; framework churn; and `key` in tray items being undocumented.

[REPO]: https://github.com/tarwin/tinyjsapp
[README]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/README.md
[LLMS]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/.vitepress/llms.ts
[HIW]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/docs/how-it-works.md
[TXMD]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/docs/txiki.md
[BACKEND]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/docs/backend.md
[TRAY]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/docs/tray.md
[MENUS]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/docs/menus.md
[HOTKEYS]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/docs/hotkeys.md
[CONFIG]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/docs/config.md
[CLI]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/docs/cli.md
[EXE]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/docs/executables.md
[API]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/docs/docs/api.md
[CHANGELOG]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/CHANGELOG.md
[CLIJS]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/cli.js
[LAUNCH]: https://github.com/tarwin/tinyjsapp/blob/b2eff50131c86dcc183805a85e47ea92d957c371/native/launcher-macos.cc
[TXIKI]: https://github.com/saghul/txiki.js
[FFI]: https://github.com/saghul/txiki.js/blob/v26.11.0/website/docs/guides/ffi.md
[MODFFI]: https://github.com/saghul/txiki.js/blob/v26.11.0/src/mod_ffi.c
[TXCLI]: https://github.com/saghul/txiki.js/blob/v26.11.0/website/docs/cli.md
[AHB]: https://github.com/alexey-lysiuk/macos-sdk/blob/main/MacOSX15.5.sdk/System/Library/Frameworks/CoreAudio.framework/Versions/A/Headers/AudioHardwareBase.h
[AHD]: https://github.com/alexey-lysiuk/macos-sdk/blob/main/MacOSX15.5.sdk/System/Library/Frameworks/CoreAudio.framework/Versions/A/Headers/AudioHardwareDeprecated.h
