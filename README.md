<img src="MySteno/Assets.xcassets/AppIcon.appiconset/AppIcon256.png" alt="MySteno app icon" width="96">

# MySteno

**Fast, accurate, private dictation for your Mac.** Press a shortcut, speak, press it again, and your words appear wherever you're typing. Everything runs on your Mac. No account, no subscription, no internet needed after setup, and nothing you say ever leaves your computer.

## Why MySteno

- **It's fast.** Your text appears in a fraction of a second. 25 seconds of speech is transcribed in under 0.2 seconds.
- **It's accurate.** MySteno uses the best on-device speech models available, so you spend less time fixing mistakes, even when you talk quickly.
- **It's private.** Your voice is processed in memory on your Mac. No recordings are saved, nothing is uploaded, and there is no analytics or telemetry.
- **It works everywhere.** Dictate into any app: email, documents, chat, code editors, the browser.
- **It stays out of the way.** MySteno lives in the menu bar, uses no CPU while idle, and needs just 100–175 MB of memory.
- **It transcribes files too.** Choose a WAV, M4A, MP3, AIFF, or CAF recording and get a text file back.
- **It learns your words.** Optionally, MySteno learns the names and jargon you use, from your fixes and your project folders, and spells them your way. Built for developers first.

## Two modes

| Mode | Model | Best for | Speed on an M5 Pro |
| --- | --- | --- | --- |
| **Speed** (default) | NVIDIA Parakeet Unified EN 0.6B | Everyday dictation | ~145× real time |
| **Accuracy** | Cohere Transcribe 2.0 | Noisy audio, difficult recordings | ~10× real time (under a second per dictation) |

Speed is the right choice for almost everyone. Accuracy runs Cohere Transcribe 2.0, a larger encoder-decoder model with an edge on heavy accents, background noise, and challenging real-world recordings where clean studio benchmarks don't tell the full story. By default Accuracy also leaves out filler words like “um” and false starts; you can turn that off in Preferences.

## Benchmarks

Measured on an Apple M5 Pro (macOS 27) with [FluidAudio](https://github.com/FluidInference/FluidAudio) 0.18.7 on LibriSpeech.

| Engine | Test set | Word error rate | Throughput |
| --- | --- | ---: | ---: |
| Speed - Parakeet Unified (int8, batch) | test-clean, all 2,620 files | **1.69%** | 177× |
| Speed - Parakeet Unified (int8, batch) | test-other (noisy), all 2,939 files | **3.21%** | 164× |
| Accuracy - Cohere Transcribe 2.0 | test-clean, first 300 files | **0.92%** | 12× |
| Accuracy - Cohere Transcribe 2.0 | test-other (noisy), first 300 files | **3.98%** | 9× |

On the same first 300 files, Speed scores 1.40% on test-clean and 4.70% on test-other, so Accuracy makes about a third fewer errors on clean speech and about 15% fewer on noisy speech. Accuracy's filler-word removal changed only 10 of those 600 transcripts (dropping words like "you know" and "ah") and cost under 0.1 percentage points against LibriSpeech's word-for-word references.

**Vocabulary.** On synthesized developer sentences read by five macOS voices, turning on the built-in software terms raised the share of jargon written correctly from 54% to 72% with Speed and from 74% to 83% with Accuracy, and one correction per term (taught with a sixth voice) raised it to 75% and 86%. With vocabulary on, none of 1,600 LibriSpeech transcripts and none of 240 sentences full of look-alike ordinary words ("get", "swift", "helm") changed.

## Requirements

- Apple silicon Mac running macOS 26.0 or later
- 16 GB of memory or more recommended for Accuracy mode
- About 600 MB of disk for Speed, optionally about 4 GB for Accuracy and 100 MB for your vocabulary

## Install

Download `MySteno.zip` from the [latest release](../../releases/latest), or [build from source](#build-from-source).

1. Unzip `MySteno.zip` and move `MySteno.app` to `/Applications`.
2. Open it. A welcome window walks you through setup while the Speed model downloads: allow the microphone, then turn on MySteno under **Accessibility** so the shortcut works in every app and MySteno can paste for you. Each step ticks off by itself, and you can try a dictation right there.
3. MySteno then lives in the menu bar, not the Dock. To see the welcome window again, choose **Setup Guide…** from the MySteno menu.

**First launch:** MySteno isn't notarized by Apple (that needs a paid Apple Developer membership), so macOS blocks it the first time. Open it once and dismiss the warning, then go to **System Settings → Privacy & Security**, scroll down, click **Open Anyway** next to the MySteno message, and confirm. You only need to do this once. (Right-clicking the app and choosing **Open** no longer bypasses this on macOS 15 and later.)

## Use

**Dictate**

1. Click into any text field.
2. Press `⌃⌥T` (Control-Option-T) and speak.
3. Press `⌃⌥T` again. Your text is pasted where you were typing.

The menu bar icon turns into a timer while you record. Your last 10 dictations are under **Transcript History** in the menu; click one to copy it, or choose **Clear History** to remove them all. If your Mac goes to sleep while you're recording, MySteno still transcribes what you said and adds it to Transcript History.

**Choose a microphone**

Pick one under **Microphone** in the MySteno menu. **System Default** follows the input selected in System Settings.

**Transcribe a file**

Choose **Choose Audio File…** from the menu. The first time, pick a folder for transcripts (for example `~/Documents/MySteno Output`). Each file becomes a UTF-8 text file with the same name, and existing files are never overwritten (`interview.txt`, `interview-2.txt`, …).

**Teach MySteno your words**

Turn on **Use my vocabulary** in **Preferences → Vocabulary** (it downloads a 100 MB helper model). MySteno then:

- knows common software terms such as Kubernetes, PostgreSQL, kubectl and OAuth (you can turn the built-in list off);
- learns product, library and type names from project folders you add, and rescans them every few hours;
- learns from your fixes: choose **Transcript History → Correct Transcript…**, fix the misheard words, and MySteno lists the names it will learn;
- uses any words you add yourself.

A learned word is only used when the audio supports it, so ordinary words like "get" or "swift" are left alone. MySteno keeps only the words themselves, never transcripts or file contents, and you can remove any word or forget everything it learned. Vocabulary is off by default.

**Preferences**

- **General:** launch at login, transcript output folder
- **Transcription:** default mode, paragraph breaks after pauses (off by default), filler-word removal for Accuracy (on by default), maximum recording length (30 minutes by default), install or remove models
- **Vocabulary:** turn your vocabulary on or off, built-in software terms, project folders to learn from, your words
- **Shortcut:** change or reset the global shortcut

## Privacy

- Audio is captured and processed in memory. Dictation never writes audio to disk.
- The network is used only to download model files from Hugging Face.
- Transcripts go only to the app you're typing in or the folder you choose. Pasting briefly uses the clipboard, then puts back what you had copied.
- Transcript History stays in memory and is cleared when MySteno quits or when you choose **Clear History**. Notifications never contain transcript text.
- Your vocabulary stores only words, how often they come up, and access to the folders you chose. Project folders are read, never changed.

## Troubleshooting

- **The shortcut does nothing or nothing is pasted.** Choose **Setup Guide…** from the MySteno menu and check that Accessibility is ticked. If MySteno is turned on in System Settings but still doesn't work (this can happen after replacing the app), run `tccutil reset Accessibility dev.guptadhruv.mysteno`, reopen MySteno, and allow it again.
- **Nothing is transcribed, or the wrong microphone is used.** Check **System Settings → Privacy & Security → Microphone**, and the **Microphone** choice in the MySteno menu.
- **AirPods record nothing while your iPhone plays audio through them.** AirPods can't send sound to your Mac while they're busy with another device. MySteno notices the silence within half a second, switches to your Mac's built-in microphone for that recording, and says so in the menu.
- **Reporting a bug.** Include the logs from right after the problem:

  ```sh
  /usr/bin/log show --last 15m --info --style compact --predicate 'subsystem == "dev.guptadhruv.mysteno"'
  ```

## Uninstall

1. Turn off **Launch MySteno at login** in Preferences, then quit MySteno.
2. Delete `MySteno.app`.
3. Delete `~/Library/Containers/dev.guptadhruv.mysteno` (in Finder, **Go → Go to Folder…**). This removes the downloaded models (about 600 MB for Speed, plus about 4 GB for Accuracy and 100 MB for vocabulary), your vocabulary, and MySteno's settings.
4. Optionally, remove MySteno from **Microphone** and **Accessibility** in **System Settings → Privacy & Security**.

## Build from source

Requires Xcode 27 or later on an Apple silicon Mac.

1. Clone this repository and open `MySteno.xcodeproj`.
2. Under **Signing & Capabilities**, choose your own team. If Xcode says the bundle identifier isn't available, change it to one of your own, such as `com.yourname.mysteno`.
3. Choose **Product → Run**.

Swift Package Manager fetches the one dependency, [FluidAudio](https://github.com/FluidInference/FluidAudio), automatically.

## License

MySteno's code is released under the [MIT License](LICENSE). The speech models are not part of this repository and keep their own licenses: NVIDIA Parakeet Unified EN 0.6B is under the [NVIDIA Open Model License](https://www.nvidia.com/en-us/agreements/enterprise-software/nvidia-open-model-license/), Cohere Transcribe 2.0 is under Apache 2.0, and the NVIDIA Parakeet CTC 110M model used for vocabulary is under CC-BY-4.0. MySteno downloads Core ML conversions published by FluidInference on Hugging Face.