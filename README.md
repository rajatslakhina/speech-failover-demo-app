# Speech Failover — demo app

**Watch a dictation survive its speech engine crashing, hanging, running hot and disagreeing about word boundaries, and see exactly which words each engine wrote, what was re-heard, and what was declared lost.**

This is the companion app for [**speech-failover-kit**](https://github.com/rajatslakhina/speech-failover-kit), a Swift package for hot failover between on-device speech recognisers. It depends on the library as a remote Swift package (`upToNextMajorVersion` from `1.1.9`), and the committed `Package.resolved` pins the exact version the screenshots below were taken with.

| Crash: the replacement re-hears from 1.10 s, one re-heard word is dropped, nothing is lost | Mid-run, after the failover: the system recogniser is listening; "going" was re-heard and dropped; "the next" is its volatile guess (outlined) right of the watermark |
|---|---|
| <img src="Demo/Screenshots/crash.png" width="300" alt="Crash scenario finished: 17 words, 1 engine switch, 1 re-heard word dropped, 0.00 s declared lost"> | <img src="Demo/Screenshots/crash-mid-run.png" width="300" alt="Crash scenario mid-run, after the failover: listening with the system recogniser, 12 words final, 1 re-heard word dropped, 'the next' volatile right of the watermark, dashed tick at the 1.10 s replay start"> |
| **Hang, small buffer:** 0.85 s declared lost, shown in red in the strip and the text | **Budget used up:** two crashes, one failover allowed, the rest declared lost |
| <img src="Demo/Screenshots/hang.png" width="300" alt="Hang scenario: 15 words, 0.85 s declared lost"> | <img src="Demo/Screenshots/budget.png" width="300" alt="Budget scenario: stopped after the failover budget was used up, 4.55 s declared lost"> |

| **Boundaries differ:** "while" kept across the seam | **Merged words:** the merged word's tail declared lost |
| <img src="Demo/Screenshots/disagree.png" width="300" alt="Boundaries scenario: 17 words, one word kept across the seam"> | <img src="Demo/Screenshots/merged.png" width="300" alt="Merged scenario: 16 words, 0.35 s declared lost at the seam"> |

More: [hot device](Demo/Screenshots/thermal.png), [healthy](Demo/Screenshots/steady.png).

## Why this matters

An app that transcribes on device now has several engines to choose from: the system recogniser, a downloaded open model, a compact model for older phones. Any of them can die mid-sentence. Streaming recognisers finalize words with a lag, so at the moment of failure there is audio only the dead engine had heard. Restarting "from now" silently drops it; replaying carelessly writes words twice. The library's answer is a transcript watermark: replay from it, drop any word that repeats audio already settled, keep a word that starts behind it but overlaps the previous word by no more than a small allowance, and declare anything that cannot be recovered as lost. This app lets you see each of those decisions happen.

## What you're looking at

- **The strip** is the audio. Coloured blocks are finalized words, coloured by the engine that finalized them. Red is audio declared lost. A dashed tick marks where a replacement engine started re-hearing audio. The black line is the watermark: everything left of it is settled. While a run is in progress, outlined blocks are the current engine's volatile (not yet final) guess.
- **The transcript** shows the same thing as text, with lost spans inline in red.
- **The counters:** words, engine switches, re-heard words dropped (words a replacement recognised again in replayed audio, including a repeat that ran on past the watermark) and seconds declared lost. A note under them appears when a word was kept across the seam, or when a repeated word ran on past it and that audio was declared lost.
- **The badge** after a run: green "All audio transcribed" when nothing was lost; amber "Accounted for, N s declared lost" when the books close only because the loss is declared.
- **The failover log** says which engine failed, while doing what (hearing which stretch of audio, starting, or finishing), whether it timed out, who took over and from where, and why the router skipped the engines it skipped.

| Scenario | What happens |
|---|---|
| Crash | The large model crashes 3 s in; the system recogniser re-hears its unfinalized audio plus a 0.5 s pre-roll. The one word it hears twice is dropped; nothing is lost. |
| Boundaries differ | The system recogniser places every word 120 ms earlier. Its first new word, "while", starts 20 ms inside "going", already transcribed; that is within the 50 ms seam tolerance, so it is kept, clamped to start where "going" ends. |
| Merged words | The system recogniser hears "going while" as one word. It repeats "going", so it is dropped, and the 0.35 s it ran past the watermark ("while") is declared lost. (The log's "no audio it needed had left the replay buffer" is about eviction; this loss happens at the seam.) |
| Hang, small buffer | The large model hangs; the 0.5 s call timeout fires. The 0.6 s replay buffer is shorter than its 1.2 s finalization lag, so 0.85 s is declared lost, visibly. |
| Hot device | Thermal pressure: the router skips the heavy model and starts the system recogniser, which then crashes; the compact model finishes. |
| Budget used up | One failover allowed; two engines crash; the session stops and declares the rest lost instead of cycling. |
| Healthy | No faults, for comparison. |

## Design decisions

- **The app is thin on purpose.** It owns only what an app should own: the engine line-up in priority order, the device conditions, the failover policy and the scripted sentence (`Demo/DemoScenarios.swift`). The library's `SpeechFailoverUI` product runs the session and draws it, so the same views can sit in any app's debug menu.
- **Scripted engines, not the microphone.** The engines are the library's `ScriptedEngine`: deterministic stand-ins that "recognise" a fixed sentence by audio position, with injected crash, hang and start faults. Rejected: a live microphone with real models, because then no two runs would match, the failure would have to be provoked by hand, and the screenshots below could not be reproduced. The cost is that this app shows the failover logic, not recognition quality.
- **Remote, version-pinned dependency.** A local path would prove nothing about the published package; resolving from GitHub at a release tag is what a consumer does.
- **0.1 s chunks, 60 ms apart.** Small enough that the strip moves smoothly and a failover lands mid-word; paced so a run takes about five seconds and can be watched.

## Honest limits

- **No microphone and no real speech model.** Everything is scripted (see above).
- **The numbers in the screenshots belong to the resolved library version.** A later library release can change them; `Package.resolved` records which one they came from.
- **CI only builds the app.** The Simulator runs and screenshots were done by hand on a Mac (details below); no UI test asserts the numbers.
- **The hang is a polite one.** The scripted engine hangs in `Task.sleep`, which honours cancellation. The library also abandons a call that ignores cancellation (its tests cover that), but this app does not show it.
- **iPhone, portrait only.**

## How to run it

1. `git clone https://github.com/rajatslakhina/speech-failover-demo-app.git`
2. Open `Demo.xcodeproj` in Xcode (verified with Xcode 27.3; CI uses the default Xcode on GitHub's `macos-26` runners). Xcode resolves `speech-failover-kit` from GitHub.
3. Select the **Demo** scheme and an iPhone Simulator, then Build & Run.
4. Pick a scenario from the menu and press **Run**.

To open straight into a scenario and run it, pass a launch argument: `-scenario crash` (or `disagree`, `merged`, `hang`, `thermal`, `budget`, `steady`). In Xcode: Product → Scheme → Edit Scheme → Run → Arguments. From the command line:

```sh
xcodebuild -project Demo.xcodeproj -scheme Demo -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
xcrun simctl boot 'iPhone 17 Pro'   # if it is not booted yet
xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/Demo.app
xcrun simctl launch booted com.rajatlakhina.SpeechFailoverDemo -scenario crash
```

## Verification

- **Ran on a Simulator, by hand.** Each of the seven scenarios was launched with its `-scenario` argument on an iPhone 17 Pro Simulator running iOS 27.3 (Xcode 27.3, macOS), and each screenshot above was captured with `simctl io … screenshot` from that run, after the run finished (plus one mid-run capture). The app was still running after every scenario. The numbers in the screenshots are the app's own output; they match a hand trace of the scripted sentence (for example, the hang scenario's lost span is 1.65 s to 2.50 s: the last finalization promise before the hang, to the oldest audio left in the 0.6 s buffer).
- **Against the published library.** That build resolved `speech-failover-kit` **1.1.9** from GitHub; `Package.resolved` pins revision `f55aeb29a27c86cfa158e6eb767670d04fe4ab8b`.
- **CI** ([Actions](https://github.com/rajatslakhina/speech-failover-demo-app/actions)) resolves the package from GitHub at the version `Package.resolved` pins (`-onlyUsePackageVersionsFromResolvedFile`) and builds the app for the iOS Simulator on a `macos-26` runner, with Swift warnings as errors for the app target. The first run, on commit `fcea17c` (same app and pin; the next commit only added this sentence), [passed](https://github.com/rajatslakhina/speech-failover-demo-app/actions/runs/50071243719). It does not launch the app; nothing in CI checks the numbers above.

## License

MIT
