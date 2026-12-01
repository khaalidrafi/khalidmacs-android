# RUNBOOK — khalidmacs 0.1.3: first fully self-built release

State (2026-11-30): the khalidmacs launch root cause (an
emacshell-prefixed bootstrap inside the khalidmacs APK; every binary
dead on the khalidmacs applicationId) is fixed app-side and CI-side
on emacshell, and the emacshell repo now carries NOTHING khalidmacs
(Owner order 2026-11-30: "Nothing about khalidmacs belongs to
Emacshell" -- enforced by emacshell's own check.sh).  Everything
khalidmacs is built HERE, from the pinned emacshell tree.

## Steps

1. [DONE 2026-11-30] emacshell ai/main: de-personalized (branding is
   the `-Papp.labelBase` property, default Emacshell; no khalidmacs
   names anywhere; emulator-smoke.sh is base-agnostic via
   EMACSHELL_SMOKE_* env).  Commits a4c13c1, 46dc2fe, 948fe9b.
2. [DONE 2026-11-30] khalidmacs-android ai/khalidmacs: the whole
   pipeline already lived here (bootstrap+apt repo, build, install-
   smoke; e5d3f5f); 2b82f56 + 36d7062 adapted it to the de-
   personalized emacshell base: pin 948fe9b, branding via
   -Papp.labelBase=Khalidmacs, install-location-agnostic
   khalid-common.  Every push to ai/khalidmacs runs the FULL lane
   (bootstrap 1-2 h per flavor included).
3. Watch the push run (36d7062): bootstrap -> 4 signed APKs ->
   install-smoke must go GREEN end to end; the rolling
   `khalidmacs-packages[-distro]-v1` tags get published/refreshed on
   THIS repo's releases by the same run.
4. When green: cut the v0.1.3 release from the 4 APK artifacts
   (+ sha256 sidecars; notes naming the root cause, the fix and the
   self-contained CI).
5. Close out: append state lines to the repo's AI-REVIEW.org row and
   the org board (append-only law; emacshell/agent-team/TODOS.org row v0.2.2).

## Guards

- Nothing khalidmacs is ever built, published or downloaded by the
  emacshell repo again.  The generic per-base machinery (appIdBase
  pin/refusal, prefix gate, label/apkBase properties) is NOT
  khalidmacs-specific and stays in emacshell.
- Never push to `main`; `ai/main` only (the Owner fast-forwards
  `main` for devices).
- Commit identity + trailers per the global AGENTS.md law; small
  commits, one topic each.
- If the Owner replies meanwhile, his latest order wins.
