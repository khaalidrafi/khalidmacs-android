# AGENTS.md — khaalidrafi/khalidmacs-android

Local law for agents working in this repo. Global owner rules apply
on top (khaalidrafi/agent-team-ci AGENTS.md is the binding law).

## Identity & commits (HARD LAW)

- Author every commit as your model identity: `MODEL <model@provider>`.
- End every commit with BOTH trailers:

        Co-authored-by: <agent/harness> <agent@harness>
        Co-authored-by: Khalid Rafi <khaalidrafi@gmail.com>

- Never commit directly to `main`. Land work on `ai/main` /
  `ai/<topic>`; the Owner fast-forwards `main` for the devices.
- Short commit subjects (~50 chars max), description in the body.

## This repo

- khalidmacs-android — the Android layer of khalidmacs (Khalid's
  Macros), shared by the org.gnu.emacs app and Termux Emacs.
- Everything here runs ON Android: no package goes in that is not
  Android-capable.
- `khalidmacs-pkgs.el` is the package fleet: pins live in
  `package-vc-selected-packages`, installs happen only through
  `khalidmacs-android-pkgs-install` — never at load or compile time
  (use-package :vc installs during byte-compilation; that is why
  this repo does not use it).
- Termux paths come from `$PREFIX` (see `conc-prefix` in
  early-init.el); never hardcode `/data/data/com.termux`.
- Emacs-load hygiene: new files must byte-compile clean
  (`emacs -Q --batch -f batch-byte-compile FILE.el`).
