# khalidmacs-android — Khalid's Macros on Android

**khalidmacs** = **Khalid's Macros**, as in Emacs = **Ed**itor
**Mac**ros.  This repo is the Android layer of
[khalidmacs](https://github.com/khaalidrafi/khalidmacs): the
configuration shared by the `org.gnu.emacs` app and Termux Emacs
(early-init puts Termux's `$PREFIX` on `exec-path`).

The full khalidmacs config loads this file on Android through
`personal/khalid.el`; this tree also stands alone inside Termux
(`~/emacs-android`).

## Files

| File                | Role                                             |
|---------------------|--------------------------------------------------|
| `early-init.el`     | Termux `$PREFIX` on PATH                         |
| `init.el`           | Entry point: barebones + common + package fleet  |
| `barebones.el`      | The org.gnu.emacs touch/Android baseline         |
| `khalid-common.el`  | Fonts, tool-bar tab key, telega, phone dialing   |
| `khalidmacs-pkgs.el`| The khaalidrafi Android package fleet            |
| `khalid-shared.el`  | Optional extras (mu4e)                           |

## The package fleet

`khalidmacs-pkgs.el` pins the Android-capable khaalidrafi packages
via `package-vc-selected-packages`; install with
`M-x khalidmacs-android-pkgs-install`:

org-activity (activity tracking + agenda TODO goals), telega-org,
emacs-purple, lark-org, org-roam-lite-ui, org-roadmap, org-learn,
agent-org, org-awqat, org-islam, org-import, org-auto, loophabits,
elwidget.

## Activity goals (the everyday loop)

Agenda TODOs declare which app activities count towards them:

```org
* TODO Read a book
  SCHEDULED: <2026-11-28 Sat .+1d>
  :PROPERTIES:
  :ACTIVITY_REGEX: ReadEra|Moon\+Reader
  :ACTIVITY_GOAL:  15
  :END:
```

ReadEra on the phone for 15 minutes and the TODO is clocked with
that activity (`:LOGBOOK:` CLOCK lines naming the apps) and marked
DONE; the repeating date re-files itself for tomorrow.  See
[org-activity](https://github.com/khaalidrafi/org-activity), module
`org-activity-goals.el`.

## The Khalidmacs app (this repo builds the APK)

khalidmacs-android is also **configuration for
[Emacshell](https://github.com/khaalidrafi/emacshell)** and the builder
of the Android app **Khalidmacs** (Owner order 2026-11-29): the
[CI workflow](.github/workflows/khalidmacs.yml) takes the pinned
Emacshell tree (`app/pins/emacshell.txt`), applies the
[Khalidmacs overlay](app/apply.sh), and assembles the personalized app
with GitHub CI:

* **Branding** — via `-Papp.labelBase=Khalidmacs`, the two flavors ship
  as **Khalidmacs (Termux)** and **Khalidmacs (Distro)** so they stay
  distinguishable side by side.
* **`.emacs.d` bundle** — this repo's config files (`barebones.el`,
  `khalid-common.el`, `khalidmacs-pkgs.el`, `khalid-shared.el` +
  [app/khalidmacs.el](app/khalidmacs.el)) ship inside the APK as the
  `khalidmacs` site-lisp package (`files/site-lisp/` via Emacshell's
  `-Papp.autoLoadPacks=khalidmacs`), and Emacshell's personalize loader
  requires it once the GUI frame is ready (`window-setup-hook` + fallback
  timer), emitting `KHALIDMACS_STARTUP_OK`.
* **Feature flags** — built with Emacshell's build-flag system
  (`-Pemacs.features=autofill` and
  `-Papp.autofillLabel="Khalidmacs Autofill"` by default; the
  workflow's `emacs_features` input).  The autofill flag makes the app Android's
  autofill PROVIDER: passwords from the pass(1) store
  (`~/.password-store`) fill in OTHER apps; the `password-store-android`
  pkg (bundled at a pin) manages the same store from Emacs
  (auth-source-pass + the feature bridge).
* **Own identity** — `-Papp.appIdBase=khalidmacs`:
  `tech.khalidrafi.khalidmacs.{termux,distro}`, so the personal app
  installs SIDE BY SIDE with the Emacshell apps.
* **Supply chain** — the custom-prefix bootstraps are BUILT by this
  repo's own CI (the `bootstrap` job runs Emacshell's
  `scripts/build-bootstrap.sh --app-id tech.khalidrafi.khalidmacs.*`
  on the pinned tree; nothing khalidmacs is built by or fetched from
  Emacshell, Owner order 2026-11-30), pass the ELF prefix-integrity
  gate and are sha256-pinned into Emacshell's gradle check; the GNU
  Emacs APK is GPG-verified exactly as in Emacshell's CI.  The same
  build publishes this repo's OWN apt repository
  (`khalidmacs-packages[-distro]-v1` on these releases) — the app's
  sources.list points here, never at Emacshell.

Build it: **Actions → khalidmacs → Run workflow** (defaults build the
pinned Emacshell with the autofill flag; `emacshell_ref` overrides the
pin for an experiment).  Artifacts land per flavor + Android level
(`khalidmacs-{termux,distro}-android{10+,7-}-apk`).  Every artifact is
SIGNED — with the repo release keystore when the
`EMACSHELL_KEYSTORE_B64` / `EMACSHELL_KEYSTORE_PASSWORD` secrets are
set (they are; 2026-11-30), else with an ephemeral CI key that
installs but cannot upgrade a release-key install — and the
`install-smoke` job boots an emulator, INSTALLS **and LAUNCHES**
every APK (through the whole first boot: bootstrap extraction,
native Emacs start, the bundled config fleet) before any release is
cut (Owner orders 2026-11-30: "Please cover APK installation in your
tests", then "Khalidmacs crashes at launch. Bruh, please test well!",
after the v0.1.0 "App not installed as package appears to be invalid"
report and the v0.1.1 device crash).

### If Khalidmacs crashes on a device

Since Emacshell 8598ee6 (khalidmacs 0.1.2) the app writes every
uncaught Java crash to a place any file manager can read, no
permission and no running app needed:

```
/sdcard/Android/data/tech.khalidrafi.khalidmacs.termux/files/crash/crash-<timestamp>.log
/sdcard/Android/data/tech.khalidrafi.khalidmacs.distro/files/crash/crash-<timestamp>.log
```

Open it with a file manager (MIUI's own works), copy the stacktrace
out, and send it over — that report IS the crash diagnosis.
(Native crashes — SIGSEGV inside libemacs.so — bypass Java handlers
entirely; those need `adb logcat` while reproducing.)

Bumping the base: update `commit=` in `app/pins/emacshell.txt`
deliberately (the overlay verifies itself against the tree and fails
loudly on drift), then re-run the workflow.
