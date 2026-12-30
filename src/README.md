# RetroReel

A pocket darkroom for Android and iOS. Shoot, develop with film looks, cut video, make collages, then hand the result straight to Instagram, Facebook, Threads, TikTok and others. Needs Android 10 (API 29) or newer.

RetroReel works without an account. Photos, videos and edits are processed and stored on the phone. The iOS app uses Firebase Analytics and AdMob. Screenshots are in `../docs/phat_hanh/cua_hang`.

## Run it

```bash
flutter pub get
flutter run                                   # the connected device
flutter build apk --release --split-per-abi   # Android, to install by hand
flutter build appbundle --release             # Android, for Google Play
flutter build ipa                             # iOS, on a Mac with Xcode
```

The Android release is signed with the upload key named in `android/key.properties`. That file and `android/upload-keystore.jks` are kept out of git: back both up somewhere safe. Without them the build falls back to the debug key, which no store accepts.

The steps to both stores are in `../docs/PHAT_HANH.md` (Vietnamese). The version is in `pubspec.yaml`; the number after `+` must grow with every upload.

On iOS the app and its share extension exchange files through the app group `group.com.cheepsoft.PerfectCam`. Turn that group on for both targets in your developer account.

## Languages

Seventeen: English, Arabic, Burmese, Chinese (simplified), French, German, Hindi, Indonesian, Italian, Japanese, Korean, Portuguese (Brazil), Russian, Spanish, Thai, Turkish, Vietnamese. English is the default; the others are chosen in Me, Language, where "Follow phone" is also offered. Arabic runs from right to left, except film strips and the video timeline.

Every table except the Vietnamese original was translated by machine and has not been read by native speakers. Burmese needs that the most.

Sentences are written in Vietnamese in the code and looked up in `lib/l10n/<language>.dart` on their way to the screen. After changing one:

```bash
python tool/chu.py > build/chu.txt              # every sentence, in order
python tool/l10n.py ru tool/dich/ru.txt         # builds lib/l10n/ru.dart, refuses a missing line or value
python tool/may.py                              # iOS permission texts and Android shortcuts, from tool/dich/may
tool/tongues.sh ru ar ja                        # walks every screen in those languages
```

Correct a translation in `tool/dich`, never in `lib/l10n`. The rules are in `tool/dich/HUONG_DAN.md`. A new language also goes into `lib/l10n/tongues.dart`. The tests fail on any sentence missing from any language, and on any text that does not fit.

## Posting to social networks

| | Android | iOS |
|---|---|---|
| How | Lists installed networks that take this kind of file; a tap opens the network with the picture attached | Instagram opens directly for a single picture or video, which is saved to the photo library first. Everything else goes through the system share sheet |
| Words | Sent along, and copied, because Instagram and Facebook drop them | Same |
| Location | Always removed | Always removed |

No API keys. To add a network on Android, put its package name in `lib/data/phone.dart` and in `<queries>` in `AndroidManifest.xml`.

The app cannot know whether the other app finished posting. "Sent" means the picture was handed over.

## Ways in

| From | What happens |
|---|---|
| Holding the app icon | Shortcuts to the camera, import and post |
| Share in another app | Photos and videos are copied to the light table. On iOS they arrive the next time RetroReel is opened |
| `hien://go/camera`, `import`, `post` | Opens that place |

## Tests

```bash
flutter test                                    # logic and every screen, in English
tool/tongues.sh vi de ar                        # every screen in other languages
flutter build apk --debug --target-platform android-x64 -t integration_test/e2e_test.dart
tool/e2e.sh emulator-5554 clip.mp4              # the whole app on a device, screenshots in build/e2e/shots
tool/arrivals.sh emulator-5554 moi              # shortcuts, pictures shared in and out
tool/soak.sh emulator-5554 clip.mp4             # the same film exported 15 times (build integration_test/soak_test.dart first)
tool/background.sh emulator-5554                # leaves the app during a film export, the file must still arrive
tool/crowd.sh emulator-5554 2000                # a light table with thousands of pictures (debug build)
tool/crawl.sh ar                                # presses every button of every room; about 8 minutes, not part of flutter test
python tool/hostile.py build/hostile            # makes broken, odd and huge files for the next line
flutter build apk --debug --target-platform android-x64 -t integration_test/edge_test.dart && cp build/app/outputs/flutter-apk/app-debug.apk build/e2e/app-edge.apk
tool/edge.sh emulator-5554                      # those files, hurried taps and odd cuts on a device
tool/shapes.sh                                  # every screen at the sizes of iPhone SE, Pro Max and Duo (folded, open, open on its side)
tool/e2e_ios.sh <simulator id> clip.mp4         # the whole app on an iOS simulator, on a Mac; builds by itself
tool/edge_ios.sh <simulator id>                 # the files from tool/hostile.py on an iOS simulator
tool/leave_ios.sh <simulator id> clip12.mp4     # leaves the app twice during an export, then hands it a shared picture; clip of 10 s or more
flutter build apk --release -t integration_test/bench.dart   # export speed; read the log for BENCH
```

`../.github/workflows/ios.yml` compiles the iPhone app on a Mac at GitHub and runs `integration_test/smoke_test.dart` on a simulator.

iOS simulators have no camera, so the camera parts are skipped there; try them on a phone. If the app seems stuck in `leave_ios.sh`, look for a system question left open on the simulator.

`camera_avfoundation` is held at 0.11.0+1 in `pubspec.yaml`; the reason is written there.

On Windows, set `FLUTTER_ROOT` so that test screenshots include icons.

## Inside

| Where | What |
|---|---|
| `shaders/lab.frag` | All colour, grain, flare and effects. Preview and export share this one shader |
| `shaders/live.frag` | Film colour in the viewfinder |
| `shaders/canister.frag` | The 3D cassettes |
| `lib/domain` | Films, edits, video time, boards, weekly themes. Knows nothing of the interface |
| `lib/engine` | Developing, cutting, sound, metering, object removal |
| `lib/data` | The library, and what the phone is asked to do |
| `lib/ui` | Screens |
| `android/.../Reel.kt`, `ios/Runner/AppDelegate.swift` | Video decoding and encoding |
| `android/.../Lens.kt`, `ios/Runner/Lens.swift` | ISO, shutter speed, faces |
| `android/.../Darkroom.kt` | Keeps a video export going in the background |
| `ios/ShareIn` | "Share to RetroReel" on iOS |

Fonts, all OFL, in `assets/fonts`: Manrope for the interface, cut down to Latin, Vietnamese and Cyrillic; the phone supplies other scripts. Saira Extra Condensed and Be Vietnam Pro are what cassettes and captions on photos are printed in, so leave those alone.
