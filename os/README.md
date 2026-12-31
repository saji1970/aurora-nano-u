# Aurora OS

The operating system for the Aurora glasses: Android underneath, an on-device LLM agent as the interface, apps that publish capabilities instead of screens, and a store searched by what you need. The design, and what is real versus still to build, is in [docs/aurora-os-architecture.md](../docs/aurora-os-architecture.md).

| Folder | What it is | Runs where |
| --- | --- | --- |
| [`agent-core/`](agent-core) | The agent runtime (Kotlin): capabilities, ranking, fast path, model router, tool loop, policy, memory, store client; plus the simulator | any computer with Java 17+; the same code goes into the Android system app |
| [`store/`](store) | Aurora Store: device API, developer console, automated and human review | Node 22.13+ |
| [`android/`](android) | Android modules: `agent-service` (system app + llama.cpp JNI), `sdk`, `shell` (home screen), `samples/notes` | Android Studio, then the dev kit or glasses |
| [`device/aurora/glasses/`](device/aurora/glasses) | AOSP product and board config, sepolicy, overlays, init, key layout | inside the dev kit's BSP tree |
| [`kernel/`](kernel) | Temple touchpad driver (Azoteq IQS7211E; mouse and swipe modes), gesture recognisers, device-tree overlay | the BSP kernel; gesture tests run anywhere |
| [`sdk-spec/`](sdk-spec) | JSON schema for `aurora-capabilities.json` | – |
| [`scripts/fetch-models.sh`](scripts/fetch-models.sh) | downloads the default GGUF models | – |

## Try it on a computer

```sh
# 1. The store, with three demo apps from "outside developers"
cd os/store
npm run seed
STORE_ADMIN_TOKEN=review npm start          # http://localhost:8787 (catalogue, /developer.html, /review.html)

# 2. The glasses simulator (another terminal)
cd os
gradle :agent-core:run                       # http://localhost:8080
#   or type commands in the terminal:  gradle :agent-core:run --args="--cli"
```

The window shows the conversation on the left and what the glasses display on the right. GPS, Clock, Calendar, Textpad, Photos, Phone book, Video player and Web browser really work; their data, photos and videos are kept in `AURORA_DATA` (default `os/agent-core/build/sim-data`). Messages, calls, music and store apps are simulated.

- **Web browser:** with Google Chrome installed, real pages are drawn by a separate, empty, windowless Chrome whose profile is deleted when the simulator stops. Without Chrome, or with "Text", a reading view is shown. Searches use Wikipedia. Addresses on this computer or the home network are refused.
- **Camera:** "Use this computer's camera" feeds photos, clips and "what am I looking at" (read by macOS Vision on the Mac; other systems have no description). Otherwise a drawn street is used.
- **GPS:** a street map to drag, zoom and search, with walking and cycling directions. Name a place ("pretend I'm in Lisbon"), or press "Use my real location", which is off by default. Map pictures come from [OpenStreetMap](https://operations.osmfoundation.org/policies/tiles/), places from [Photon](https://photon.komoot.io) and routes from [FOSSGIS](https://routing.openstreetmap.de). They are free but ask for fair use, so they suit trying things out, not a product with many users; `AURORA_TILES_URL`, `AURORA_PLACES_URL` and `AURORA_ROUTES_URL` point to other servers. `AURORA_MAP=practice` brings back the offline practice town.
- **Voice:** "Hey Aurora" uses the browser's speech recognition, which may send sound to the browser's maker.
- **Messages and calls:** practice only. The simulator has no way to send a text or place a call; answers and incoming calls are made up ("Get a practice message", "Get a practice call"). On the glasses the same two apps (`agent-core/.../phone`) use the SIM through Android: `TelephonyLines.kt` and `PhoneComponents.kt` in `android/agent-service`. The agent is the default phone and SMS app there. Sending and calling always ask first. Picture messages (MMS) can't be shown yet.
- **Controls:** touchpad, buttons, head direction, nod and shake, battery, heat and connection are controls in the window.

Without a model the simulator answers exact commands ("take a photo", "set a timer for 5 minutes", "remember that I parked on level 3", "text Sam running late") and finds store apps for anything else ("translate this sign" → install Lingua Translate → use it). To give it the real LLM loop, run llama.cpp's server with a small instruct model and point the simulator at it:

```sh
llama-server -m qwen2.5-3b-instruct-q4_k_m.gguf --port 8081 -c 4096
AURORA_LLM_URL=http://localhost:8081 gradle :agent-core:run
```

With Ollama, name the model too:

```sh
AURORA_LLM_URL=http://localhost:11434 AURORA_LLM_MODEL=qwen3:4b-instruct gradle :agent-core:run
```

In the simulator the model handles every request while one is connected; untick "Let the AI model handle every request" under Settings to answer exact phrases without it, as the glasses do.

## Tests

```sh
cd os && gradle :agent-core:test            # agent runtime and basic apps, 38 tests
cd os/store && npm test                      # store, 6 tests
make -C os/kernel/test                       # touchpad: swipe gestures (6), mouse mode + chip set-up (12)
```

## Build for a dev kit

1. Get the QCS8550 dev kit's Android BSP building (`device/qcom/kalama`).
2. Add [`device/aurora/glasses/manifests/aurora.xml`](device/aurora/glasses/manifests/aurora.xml) to `.repo/local_manifests/` and `repo sync`.
3. Build the apps: open `os/android` in Android Studio, build `agent-service` and `shell` release APKs, sign with the platform key, copy them to `device/aurora/glasses/AuroraAgent/AuroraAgent.apk` and `AuroraShell/AuroraShell.apk`.
4. `os/scripts/fetch-models.sh`, then `lunch aurora_devkit-trunk_staging-userdebug && m`.
