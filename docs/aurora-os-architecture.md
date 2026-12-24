# Aurora OS: an Android OS built around an LLM

Aurora OS is the operating system for the Aurora glasses. It is Android underneath (AOSP on the Qualcomm board support package), but the thing the wearer uses is not a grid of apps. It is an assistant. You speak or touch the temple; the on-device language model works out what you want, calls the apps that can do it, and shows the result as a few cards on the lenses.

This document explains the design and says plainly which parts are working code in this repository, which are written but not yet built on hardware, and which need hardware or a supplier agreement. The code is in [`os/`](../os/README.md). It builds on the earlier [software platform plan](glasses-software-platform.md) and the [QCM8550 main board](glasses-board.md).

![The simulator after asking "translate this sign": no installed app can do it, so the assistant finds one in the store](images/os/sim-store-suggest.png)

## What "built like an LLM" means here

On a phone, the operating system's job is to launch apps and each app draws its own screens. On Aurora, the operating system's job is to understand a request and get it done:

| Phone OS | Aurora OS |
| --- | --- |
| Home screen of app icons | One assistant; the home screen shows its answer and cards |
| Each app draws its own UI | Apps publish **capabilities** (things they can do); the OS draws the result as cards in one consistent, glasses-safe style |
| You find and open the right app | The model picks the capability; several apps can be combined in one request |
| App store browsed by name | Store searched by **what you need** ("translate a menu"); the assistant offers to install the best match |
| Permissions asked by each app | Permissions plus an OS **policy** the model can't override: anything that sends, shares or pays needs your "yes" |

Ordinary Android apps still install and run in a window (tier 2 in the platform plan). They simply aren't reachable by voice until they add a capability manifest.

## The layers

```mermaid
flowchart TB
  subgraph Input
    V[Voice: wake word + on-device speech recognition]
    T[Temple touchpad: next / prev / select / back / assist]
    N[Notifications, timers, phone link]
  end
  subgraph Shell["AuroraShell (home screen + system UI)"]
    C[Card renderer: text, list, glance, image, confirm, action]
  end
  subgraph Agent["AuroraAgent system service"]
    F[Fast path: exact example phrases, no model]
    R[Capability registry + ranking: only ~6 tools go to the model]
    M[Model router: NPU large / CPU small / cloud / fast path, by battery and heat]
    L[LLM loop: JSON tool calls, up to 4 steps]
    P[Policy: permissions, argument checks, confirm sensitive steps]
    Mem[Memory: conversation + facts, on the glasses only]
    S[Store client: search by capability, install]
  end
  subgraph Apps
    A1[Built-in apps: Camera, Notes, Messages, Navigate, Music, Clock]
    A2[Third-party apps built with the Aurora SDK]
    A3[Ordinary Android apps, in a window]
  end
  subgraph Platform["Android (AOSP) + Qualcomm BSP"]
    LLM[llama.cpp on CPU / Adreno, later QNN on Hexagon NPU]
    HAL[HALs: camera, audio, display, thermal, sensors]
    K[Linux kernel + Aurora drivers: touchpad, privacy LED sense, arm thermistors, lens displays]
  end
  Store[(Aurora Store: catalogue, developer console, review)]
  V --> Shell
  T --> Shell
  N --> Agent
  Shell <--> Agent
  Agent <--> A1
  Agent <--> A2
  S <--> Store
  L --> LLM
  Agent --> HAL
```

### 1. The agent (the system layer)

`AuroraAgent` is a persistent, privileged system app that owns the model, the list of every capability on the device, and the request loop. Its logic is plain Kotlin in [`os/agent-core`](../os/agent-core), shared with the simulator, so it is tested on any computer. For each request:

1. **Pending question first.** If the last answer asked "Send 'running late' to Sam?", a "yes" or "no" answers it.
2. **Fast path.** Every capability lists example phrases with slots, such as `set a timer for {minutes} minutes`. An exact match runs straight away without the model: instant, and nearly free in battery. This also keeps the basics working when the model is paused for heat.
3. **Pick a model.** The router uses battery and arm temperature: the ~3B model when cool and charged, a ~0.5–1B model when warm or low, the fast path only when hot or nearly empty. A cloud model is used only if the wearer turned it on.
4. **Show the model only what matters.** A small model has a few thousand tokens to work with, so the registry ranks capabilities against the request (BM25 over titles, descriptions and examples) and offers the top six, plus "remember/recall" and "search the store".
5. **Tool loop.** The model answers with one JSON object, `{"call":{"capability":…,"args":…}}` or `{"reply":"…"}`. Decoding is constrained to JSON by a grammar, so even a small model produces valid calls. Results go back to the model, up to four steps per request.
6. **Policy, in code, outside the model.** Before any call: the capability must be one the model was offered, the arguments must match the declared types, the app must hold the Android permissions it declared, and the app must not be switched off for the assistant. Capabilities marked `sensitive` (send, post, share, pay, install) always stop for a "yes". Text that comes back from apps or web pages is treated as data, so a message or web page can't instruct the agent to do something.
7. **Answer.** A short spoken reply plus cards, rendered by the shell.

### 2. Apps as tools: the capability manifest and SDK

An Aurora app is an ordinary Android app with two additions:

- `assets/aurora-capabilities.json`, describing what it can do ([schema](../os/sdk-spec/aurora-capabilities.schema.json));
- a service built on `AuroraCapabilityService` from the [SDK](../os/android/sdk), which runs a capability and returns a sentence, optional data and optional cards.

```json
{ "id": "com.example.notes.add", "title": "Add a quick note",
  "description": "Saves a short note or list item on the glasses.",
  "params": [{ "name": "text", "type": "string", "description": "the note" }],
  "risk": "act", "examples": ["quick note {text}", "jot down {text}"] }
```

The OS reads the manifest straight from the APK when the app is installed, without starting the app, and binds to the app's service only when one of its capabilities is used. The service is protected by a permission only the OS holds, so other apps can't call it. A complete third-party app with no screens at all is in [`os/android/samples/notes`](../os/android/samples/notes).

### 3. The shell: one screen, made of cards

`AuroraShell` replaces Launcher3. It shows the time, which model is answering, what it heard, the reply, and the cards. Black is see-through on the lenses, so everything is bright on black, and the display fades after 8 seconds without input. The touchpad drives Android's focus navigation (like a TV remote): swipe to move, tap to select, two-finger tap for back, long press to talk. Card types: text, list, glance (one big number such as "5:00" or "↑ 200 m"), image, confirm (Yes/No) and action (a suggestion, or a button that opens an app's own screen when cards aren't enough, such as a map or viewfinder).

![Sensitive steps wait for a yes](images/os/sim-confirm-message.png)

### 4. The on-device model

| | Default | Size | Why |
| --- | --- | --- | --- |
| Large | Qwen2.5-3B-Instruct, Q4_K_M | ~2.0 GB | good tool calling for its size, Apache-2.0 licence |
| Small | Qwen2.5-0.5B-Instruct, Q8_0 | ~0.5 GB | runs on two cores when the arms are warm |
| Cloud (optional, off by default) | any OpenAI-compatible API, through the phone | – | hard questions, only if the wearer allows it |

Both run through llama.cpp ([`os/android/agent-service/src/main/cpp`](../os/android/agent-service/src/main/cpp)), pinned to release b13250, with JSON-grammar decoding and reuse of the cached prompt prefix so that each step of a request only processes the new tokens. Prefill on the CPU is the slow part on a phone-class chip, which is why the fast path and the prefix cache matter. Speeds have to be measured on the dev kit; as a planning figure, a 3B Q4 model on Snapdragon 8 Gen 2-class CPU cores generates in the low tens of tokens per second, so a typical tool call takes about one to three seconds after the prompt is processed.

The Hexagon NPU (about 48 TOPS) is the right home for the large model: it processes prompts much faster at lower power. Qualcomm's tools for that (the QNN SDK and its Genie LLM runtime) are downloadable from Qualcomm's developer site after signing in and accepting their licence; an NPU engine plugs in behind the same `LlmEngine` interface. The [Aurora-Nano co-processor](aurora-nano-glasses.md) could take over wake word and the small model later.

### 5. The Aurora Store

[`os/store`](../os/store) is a working store server with no dependencies beyond Node 22:

- **Developer console:** register for an API key, upload an APK, see the automated checks and reviewer notes.
- **Automated review on upload:** reads `aurora-capabilities.json` out of the APK, checks it with the same rules the OS uses, checks the APK's package name matches, requires version codes to go up and app ids to stay with their owner, blocks face recognition of people and covert recording, and flags camera, microphone or location use without a disclosure and anything that sends, shares or pays but isn't marked sensitive.
- **Human review queue:** a reviewer sees the findings and the exact capabilities the assistant will be able to call, then publishes or rejects with a note.
- **Device API:** catalogue, capability search, manifest, and download with a SHA-256 the glasses verify before installing.

On the glasses the agent searches the store by need and installs with Android's PackageInstaller after the wearer says yes.

![Reviewer queue with automated findings](images/os/store-review.png)

## Getting there without a direct Qualcomm agreement

A direct Qualcomm customer agreement is only needed for a custom board around the QCM8550 itself. Everything up to that point can be done without one:

| Piece | Where it comes from | Agreement needed |
| --- | --- | --- |
| AOSP | Google, open source | none |
| Linux kernel and the Qualcomm open-source Android projects | public on CodeLinaro (GPL / Apache) | none |
| Closed vendor parts: GPU driver, camera ISP, audio DSP, Hexagon, Wi-Fi firmware | the **dev kit's BSP** (Thundercomm C8550, Lantronix Open-Q 8550 and similar QCS8550 kits), licensed by the kit maker when you buy the kit | the kit maker's licence, not a Qualcomm NDA |
| NPU tools (QNN, Genie) | Qualcomm developer site, free sign-in and licence acceptance | no NDA |
| Everything in `os/` | this repository | none |
| A custom QCM8550 board with the 5G modem, carrier certification | Qualcomm directly, or through an ODM (Thundercomm, Quectel) who holds the agreement | yes, or via the ODM |

So the plan is to build Aurora OS on a QCS8550 dev kit first (`lunch aurora_devkit-trunk_staging-userdebug`), keep the closed parts behind standard Android HALs so they can be swapped, and use an ODM's agreement when the glasses board is made. The QCS8550 kits have no cellular modem; that is the one QCM8550 feature that waits for the custom board.

## What is real, what is written, what needs hardware

| Part | Status | How it was checked |
| --- | --- | --- |
| Agent runtime (registry, ranking, fast path, model router, tool loop, policy, memory, store client) | **Working** | 13 unit tests, including a full find → install → use run against a store server |
| Simulator (agent with simulated apps in a browser page drawn like the lens) | **Working** | run here; screenshots above |
| Aurora Store (server, developer console, review queue, device API, seed apps) | **Working** | 6 tests, including upload → automated review → approve → search → download with checksum |
| Capability manifest format and JSON schema | **Working** | every manifest in the repo passes both the OS and store checks |
| llama.cpp engine (C++), with JSON grammar and prompt-prefix reuse | **Builds and links** (host) | compiled against llama.cpp; not run here because no model file could be downloaded in this environment |
| Temple touchpad gesture recogniser | **Working** | 6 host tests |
| Temple touchpad kernel driver | **Compiles** as a module against Linux 6.8 | needs the real controller's register map (placeholder until EVT part selection) |
| Agent system service, SDK, shell, sample app (Android/Kotlin) | **Builds; run on the Android 16 emulator** without the llama.cpp library | the native model library is not built or run yet; not run as a privileged system app |
| Texts and calls through the SIM | **Tested on the Android emulator's pretend SIM** | no real SIM, network, VoLTE or emergency call has been tried; no MMS |
| AOSP device tree, sepolicy, overlays, init, key layout | **Written, not yet built** | needs the dev kit's BSP tree to build against |
| Device-tree overlay (touchpad, privacy-LED sense, arm thermistor, two DSI links) | **Draft** | pin and ADC numbers marked `TODO(EVT)` come from the main-board schematic |
| Lens display panel drivers, waveguide calibration | **Not started** | come from the microLED/waveguide vendor |
| Wake word, on-device speech recognition | **Hooked up, not built** | shell uses Android's on-device `SpeechRecognizer`; wake word needs the audio DSP SDK or an open model such as openWakeWord |
| NPU (Hexagon) model engine | **Not started** | needs QNN/Genie and the dev kit |
| 5G modem | **Waits for the custom board** | QCM8550 board via an ODM; the radio HAL and VoLTE (IMS) come with its BSP |

## Next steps

1. Buy a QCS8550 dev kit and get its Android BSP building unchanged.
2. Build `os/android` in Android Studio; install AuroraAgent and AuroraShell on the kit; run `os/scripts/fetch-models.sh` and push the models.
3. Measure model latency and power on the kit; tune the router thresholds and the number of tools offered.
4. Add the NPU engine with QNN/Genie and compare.
5. Add the device tree to the BSP build and produce the first `aurora_devkit` system image.
6. Host the store (any small server) and invite the first outside developers with the SDK and the notes sample.
