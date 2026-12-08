# AI prompts used for this build

The prompts, in the order they were given, with what happened to each.

## 1. The FrameGuard build prompt

The full specification — mission, non-negotiables, target file tree, the
contracts in section 4, the 15 tests, the verification gates, the phase
breakdown and the LOG.md rules.

Kept verbatim in the repo root as
[`../FrameGuard_build_prompt.md`](../FrameGuard_build_prompt.md). It is
deliberately not copied into this file: a second copy is a second thing to
drift, and this file is read while the prompt is being followed. Every phase
in `LOG.md` maps to a phase number in that document.

First instruction given alongside it: start in plan mode, read the file, read
the tree and phase list back, confirm nothing is ambiguous, then switch to
build mode — and do not skip the verification gates.

## 2. Where to put the project

Asked whether to nest a fresh `frame_guard/` project inside `G:\work` or
reuse the directory that already held a default `flutter create` template.
Answer: **reuse `G:\work` in place**, rename the package `work` →
`frame_guard`, delete the counter demo. The spec's `frame_guard/` tree is
therefore mapped onto the repo root. Recorded in `LOG.md` with what it cost.

## 3. Device strategy

No phone was connected while phases 1–6 were built. Answer: **a phone will be
connected for phases 7 and 8** — a Samsung SM-A225F (Android 13) turned up
before the on-device gate and is the device the numbers in `LOG.md` come
from.

## 4. Capture storage: a spec conflict, put to the user instead of resolved silently

The spec contradicts itself. Section 5 says captures are written "to the app
documents directory"; section 2 says "**one package:** `camera`" — and the
documents directory is only reachable through `path_provider`. I had already
checked where `camera` writes by itself (`getCacheDir()` on Android,
`FileManager.default.temporaryDirectory` on iOS), so the default outcome was
photos living in cache the OS is free to clear.

Presented as three options (add `path_provider`; keep one package and accept
the temp dir; keep one package and re-name the file inside temp). Answer:
**add `path_provider`** — pure Dart, no native code written by us, same class
of utility as the already-permitted `cupertino_icons`. The deviation from
"one package" is recorded in `LOG.md`, in the `pubspec.yaml` comment and in
`README.md`.

## Prompts that led nowhere

None were dropped silently: everything asked for was either built or the
conflict was settled in `LOG.md`. The one rejected path worth naming is the
alternative reading of the alignment recipe in section 4.4 step 3 — "the
dominant bin gives the dominant edge direction; fold it onto the nearest
axis". Implemented literally it biases every tilt reading positive (a
perfectly level frame can never read 0°). The spec's structure was kept and
only the sub-bin reading replaced with an energy-weighted circular mean;
worked example in `LOG.md`, proof in `test/frame_quality_test.dart` tests
5 and 6.
