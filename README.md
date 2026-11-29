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
