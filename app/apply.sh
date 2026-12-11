#!/usr/bin/env bash
# apply.sh -- produce the Khalidmacs app tree from Emacshell.
#
# khalidmacs-android is CONFIGURATION FOR EMACSHELL and the builder of
# the Android app Khalidmacs (Owner order 2026-11-29): it takes the
# pinned Emacshell tree and patches it for the branding and
# personalization of Khalidmacs:
#
#   1. BRANDING: the app labels come from the -Papp.labelBase Gradle
#      property, passed by this repo's workflow as
#      -Papp.labelBase=Khalidmacs ("Khalidmacs (Termux)" /
#      "Khalidmacs (Distro)" -- distinguishable side by side); the
#      autofill service label comes from -Papp.autofillLabel
#      (emacshell >= v0.2.3 generates it as a resValue).  The
#      launcher icon -- the Android app's logo itself, NOT the fancy
#      splash image (Owner order, Discord 2026-12-04) -- rides the
#      same way: app/icon/res is staged into the pinned tree and
#      passed via -Papp.iconName=khalidmacs_icon +
#      -Papp.iconDir=branding/icon/res (Khalidmacs's violet K where
#      the base ships its violet E).  No emacshell file is patched
#      for ANY label or the logo anymore -- the branding patch is
#      GONE (Owner order 2026-12-01).
#   2. .emacs.d BUNDLE: this repo's config files (barebones.el,
#      khalid-common.el, khalidmacs-pkgs.el, khalid-shared.el, and
#      the personal/ config ELs -- Owner order, Discord 2026-12-05:
#      the app bundles the personal config too) become
#      the `khalidmacs' site-lisp package inside the APK (Emacshell's
#      dynamic discovery installs every directory under assets/
#      emacshell/ to ~/.emacs.d/site-lisp/<name>/ and puts it on
#      EMACSLOADPATH), and Emacshell's AUTO-LOAD PACKS (emacshell >=
#      v0.2.3: -Papp.autoLoadPacks=khalidmacs) require the pack's
#      entry point for every INTERACTIVE Emacs AFTER the GUI frame is
#      up -- so the personal config reaches even installs whose
#      first-boot init.el predates it, and no emacshell file is
#      patched for it either (the site-start patch is GONE too).
#      app/khalidmacs.el still defers its own frame/font/toolbar
#      setup until `window-setup-hook' (it runs directly when the
#      base's loader requires it at window-setup time).
#   3. RELEASE RENDERING STABILITY: EmacsSurfaceView renders into its own
#      software ARGB_8888 Bitmap.  Setting android:hardwareAccelerated="false"
#      on EmacsActivity in emacs/src/main/AndroidManifest.xml avoids HWUI
#      GPU texture bloat/reclaim OOMs and hwuiTask crashes in release
#      builds as well as debug builds.
#
# Every patch below fails LOUDLY when the pinned tree drifts -- a
# silent miss would ship an unbranded or unconfigured app.
#
# Usage: app/apply.sh <emacshell-dir>   (run from the repo root)
set -euo pipefail

[ $# -eq 1 ] || { echo "usage: app/apply.sh <emacshell-dir>" >&2; exit 2; }
ES="$1"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

[ -f "${ES}/app/build.gradle" ] || {
    echo "error: ${ES} does not look like the Emacshell tree" >&2; exit 1; }

# ---------------------------------------------------------------- branding
if grep -q 'name="application_name"' \
      "${ES}/app/src/main/res/values/strings.xml" 2>/dev/null; then
    echo "error: branding drift: emacshell's main strings.xml defines application_name again (should be resValue-only from -Papp.labelBase)" >&2; exit 1; fi
grep -q "resValue 'string', 'application_name', \"\${labelBase} (Termux)\"" \
    "${ES}/app/build.gradle" || {
    echo "error: branding drift: app/build.gradle no longer derives the flavor labels from -Papp.labelBase (re-derive the overlay)" >&2; exit 1; }

# --------------------------------------------------- software rendering flag
emacs_manifest="${ES}/emacs/src/main/AndroidManifest.xml"
[ -f "${emacs_manifest}" ] || {
    echo "error: ${emacs_manifest} missing (Emacshell layout drift?)" >&2; exit 1; }
python3 - "${emacs_manifest}" <<'PY'
import pathlib, sys

p = pathlib.Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
marker = 'android:name="org.gnu.emacs.EmacsActivity"'
idx = text.find(marker)
if idx == -1:
    sys.exit(f"error: {marker} not found in {p}")
tag_start = text.rfind("<activity", 0, idx)
tag_end = text.find(">", idx)
if tag_start == -1 or tag_end == -1:
    sys.exit(f"error: malformed <activity> block for EmacsActivity in {p}")
attrs = text[tag_start:tag_end]
if 'android:hardwareAccelerated="true"' in attrs:
    sys.exit(f"error: EmacsActivity explicitly sets hardwareAccelerated=true in {p}")
if 'android:hardwareAccelerated="false"' not in attrs:
    updated = text[:idx + len(marker)] + '\n            android:hardwareAccelerated="false"' + text[idx + len(marker):]
    p.write_text(updated, encoding="utf-8")
    text = updated
idx = text.find(marker)
tag_start = text.rfind("<activity", 0, idx)
tag_end = text.find(">", idx)
if 'android:hardwareAccelerated="false"' not in text[tag_start:tag_end]:
    sys.exit(f"error: failed to verify android:hardwareAccelerated=\"false\" on EmacsActivity in {p}")
PY

# ------------------------------------------------------------ .emacs.d bundle
site_lisp="${ES}/app/src/emacshell/assets/emacshell/khalidmacs"
mkdir -p "${site_lisp}"

# The dashboard ships in the pack (Owner order, Discord 2026-12-02:
# branded first screen).  The shared file is byte-identical to
# the desktop khalidmacs repo's personal/khalidmacs-dashboard.el.
for f in barebones.el khalid-common.el khalidmacs-pkgs.el khalid-shared.el khalidmacs-dashboard.el; do
    [ -f "${HERE}/${f}" ] || { echo "error: ${f} missing from the khalidmacs-android repo root" >&2; exit 1; }
    cp "${HERE}/${f}" "${site_lisp}/${f}"
done

# The PERSONAL config ELs (Owner order, Discord 2026-12-05:
# khalidmacs-android bundles the personal config): the same files
# the desktop khalidmacs loads.  The LOAD order lives in
# app/khalidmacs.el (keybindings first -- it defines the leader
# machinery -- org last); this loop only copies.  Fail loudly if
# any personal file is missing: a silent miss would ship a
# half-personal config, and drift-check that the entry actually
# loads every one of them.
for f in khalid-keybindings khalid-comm khalid-llm khalid-org; do
    [ -f "${HERE}/personal/${f}.el" ] || {
        echo "error: personal/${f}.el missing from the khalidmacs-android repo" >&2; exit 1; }
    cp "${HERE}/personal/${f}.el" "${site_lisp}/${f}.el"
done
for f in khalid-keybindings khalid-comm khalid-llm khalid-org; do
    grep -q "\"${f}\"" "${HERE}/app/khalidmacs.el" || {
        echo "error: app/khalidmacs.el no longer loads ${f}.el (bundling drift)" >&2; exit 1; }
done

# The BRANDING PASS is pure Elisp now (Owner order, Discord
# 2026-12-03: "you don't need to modify Android code to change
# startup buffer.  It can be changed through EL."): this overlay
# ships khalidmacs-early.el in the pack; the base's site-start loads
# it before user init and the first frame.  No -Papp branding
# property is passed anywhere anymore.
cp "${HERE}/khalidmacs-early.el" "${site_lisp}/khalidmacs-early.el"
[ -s "${HERE}/app/icon/khalidmacs-logo.png" ] || {
    echo "error: app/icon/khalidmacs-logo.png missing" >&2; exit 1; }
cp "${HERE}/app/icon/khalidmacs-logo.png" "${site_lisp}/khalidmacs-logo.png"
grep -q 'initial-buffer-choice' "${site_lisp}/khalidmacs-early.el" || {
    echo "error: khalidmacs-early.el no longer sets initial-buffer-choice (drift)" >&2; exit 1; }
grep -q 'inhibit-startup-screen' "${site_lisp}/khalidmacs-early.el" || {
    echo "error: khalidmacs-early.el no longer suppresses the splash (drift)" >&2; exit 1; }

grep -q 'file-name-directory (or load-file-name buffer-file-name)' \
    "${site_lisp}/khalid-common.el" || {
    echo "error: khalid-common.el no longer loads barebones dir-relatively (drift)" >&2; exit 1; }
if grep -qE ':vc[[:space:]]' "${site_lisp}/khalid-common.el"; then
    echo "error: khalid-common.el must not use :vc (use-package :vc fetches/clones at startup)" >&2; exit 1; fi

cp "${HERE}/app/khalidmacs.el" "${site_lisp}/khalidmacs.el"

# ------------------------------------------------- auto-load wiring (base)
# The base (emacshell >= v0.2.3) requires every -Papp.autoLoadPacks
# pack at window-setup time itself; the old site-start.el patch is
# GONE.  Fail loudly if the pinned tree predates the base capability
# (the overlay would silently lose the config reach otherwise).
personalize="${ES}/app/src/emacshell/assets/emacshell/emacshell/emacshell-personalize.el"
[ -f "${personalize}" ] || {
    echo "error: emacshell drift: no emacshell-personalize.el in the pinned tree (the auto-load pack capability is missing; the pin predates v0.2.3?)" >&2; exit 1; }
grep -q "emacshell-personalize" \
    "${ES}/app/src/emacshell/assets/emacshell/emacshell/site-start.el" || {
    echo "error: emacshell drift: site-start no longer loads the personalize loader" >&2; exit 1; }
grep -q "app.autoLoadPacks" "${ES}/app/build.gradle" || {
    echo "error: emacshell drift: -Papp.autoLoadPacks no longer exists in app/build.gradle" >&2; exit 1; }

# The pack early-EL phase (emacshell >= 733ab84, Owner order,
# Discord 2026-12-03: branding through EL, not Android code -- any
# downstream can brand, the base stays generic): site-start must
# load each pack's <name>-early.el before user init; this overlay's
# whole branding pass rides that phase.  Fail loudly if the pinned
# tree predates the capability.
grep -q 'emacshell-personalize--load-early-packs' \
    "${ES}/app/src/emacshell/assets/emacshell/emacshell/site-start.el" || {
    echo "error: emacshell drift: site-start no longer loads pack early EL (the pure-EL branding phase is missing; the pin predates 733ab84? -- branding would silently stop at the splash)" >&2; exit 1; }
grep -q -- '-early.el' "${personalize}" || {
    echo "error: emacshell drift: emacshell-personalize.el no longer loads <name>-early.el" >&2; exit 1; }
# And nothing of the retired -Papp branding controls may return
# (they were the wrong layer: startup buffer/splash/logo are EL).
if grep -q 'app\.inhibitSplashScreen\|app\.startupBuffer' "${ES}/app/build.gradle"; then
    echo "error: emacshell drift: the retired branding build properties (-Papp.inhibitSplashScreen / -Papp.startupBuffer) returned to app/build.gradle" >&2; exit 1; fi

# ----------------------------------------------------------- launcher icon
# The app LOGO (the Android launcher icon itself, NOT the fancy
# splash image -- Owner order, Discord 2026-12-04) is generic base
# capability (Owner order, Discord 2026-12-04: "I asked for a feature
# in Emacshell to change the Android app's logo itself"): the base
# manifest points the application icon at the EMACSHELL_ICON_NAME
# mipmap placeholder, and this overlay ships Khalidmacs's own K icon
# (family-styled after Emacshell's E) via -Papp.iconName +
# -Papp.iconDir -- no Emacshell file is patched for it.  Fail loudly
# if the pinned tree predates the capability.
grep -q 'app.iconName' "${ES}/app/build.gradle" || {
    echo "error: emacshell drift: -Papp.iconName (the app logo feature) is missing from the pinned tree (the pin predates the logo capability?)" >&2; exit 1; }
grep -q 'EMACSHELL_ICON_NAME' "${ES}/app/src/main/AndroidManifest.xml" || {
    echo "error: emacshell drift: the manifest icon is not the EMACSHELL_ICON_NAME placeholder (the pin predates the logo capability?)" >&2; exit 1; }
icon_res="${ES}/branding/icon/res"
rm -rf "${ES}/branding/icon"
mkdir -p "${icon_res}"
cp -R "${HERE}/app/icon/res/." "${icon_res}/"
for f in mipmap-anydpi/khalidmacs_icon.xml mipmap-anydpi-v26/khalidmacs_icon.xml \
         drawable/khalidmacs_icon_foreground.xml drawable/khalidmacs_icon_monochrome.xml \
         drawable-nodpi/khalidmacs_icon_art.png values/khalidmacs_icon_colors.xml; do
    [ -s "${icon_res}/${f}" ] || {
        echo "error: ${HERE}/app/icon/res/${f} missing (the khalidmacs logo is incomplete)" >&2; exit 1; }
done

# --------------------------------------------------- password-store-android
psa_pin="${HERE}/app/pins/password-store-android.txt"
[ -f "${psa_pin}" ] || { echo "error: ${psa_pin} missing" >&2; exit 1; }
psa_repo="$(sed -n 's/^repo=//p' "${psa_pin}")"
psa_commit="$(sed -n 's/^commit=//p' "${psa_pin}")"
[ -n "${psa_repo}" ] && [ -n "${psa_commit}" ] || {
    echo "error: password-store-android pin incomplete" >&2; exit 1; }
psa_dir="$(mktemp -d)"
trap 'rm -rf "${psa_dir}"' EXIT
git init -q "${psa_dir}"
git -C "${psa_dir}" remote add origin "${psa_repo}"
git -C "${psa_dir}" fetch --depth 1 origin "${psa_commit}"
git -C "${psa_dir}" checkout -q FETCH_HEAD
psa_site_lisp="${ES}/app/src/emacshell/assets/emacshell/password-store-android"
mkdir -p "${psa_site_lisp}"
cp "${psa_dir}/password-store-android.el" "${psa_site_lisp}/"
cp "${psa_dir}/scripts/pass-android" "${psa_site_lisp}/"
cp "${psa_dir}/README.md" "${psa_site_lisp}/"
[ -s "${psa_site_lisp}/password-store-android.el" ] || {
    echo "error: password-store-android.el empty at the pin (drift?)" >&2; exit 1; }

# ------------------------------------------------------------- org-awqat pin
# The Salah-times engine of the dashboard (Owner order, Discord
# 2026-12-05: prayer times on the dashboard, offline): org-awqat.el is
# pinned and bundled in the pack like password-store-android, so the
# dashboard has its times from the very first boot -- no fleet
# install needed.  The fleet still lists org-awqat (the desktop
# installs it as an ordinary package).
awqat_pin="${HERE}/app/pins/org-awqat.txt"
[ -f "${awqat_pin}" ] || { echo "error: ${awqat_pin} missing" >&2; exit 1; }
awqat_repo="$(sed -n 's/^repo=//p' "${awqat_pin}")"
awqat_commit="$(sed -n 's/^commit=//p' "${awqat_pin}")"
[ -n "${awqat_repo}" ] && [ -n "${awqat_commit}" ] || {
    echo "error: org-awqat pin incomplete" >&2; exit 1; }
awqat_dir="$(mktemp -d)"
trap 'rm -rf "${psa_dir}" "${awqat_dir}"' EXIT
git init -q "${awqat_dir}"
git -C "${awqat_dir}" remote add origin "${awqat_repo}"
git -C "${awqat_dir}" fetch --depth 1 origin "${awqat_commit}"
git -C "${awqat_dir}" checkout -q FETCH_HEAD
awqat_site_lisp="${ES}/app/src/emacshell/assets/emacshell/khalidmacs"
cp "${awqat_dir}/org-awqat.el" "${awqat_site_lisp}/"
[ -s "${awqat_site_lisp}/org-awqat.el" ] || {
    echo "error: org-awqat.el empty at the pin (drift?)" >&2; exit 1; }
grep -q 'org-awqat-format-hijri-arabic' "${awqat_site_lisp}/org-awqat.el" || {
    echo "error: the pinned org-awqat.el predates the Arabic Hijri formatter (pin 52074ef+)" >&2; exit 1; }

# --------------------------------------------------- completion + comm pins
# vertico + orderless + marginalia + telega-org, single-EL packages
# pinned and bundled in the pack like org-awqat (Owner order, Discord
# 2026-12-11: "khalidmacs-android doesn't have vertico, telega-org
# which it had earlier") -- completion and the Org chat list work from
# the very first boot, no network fleet install needed.  The fleet
# entries stay (a Termux install upgrades them as ordinary packages).
# telega itself is NOT bundled (tdlib + server build); telega-org.el
# needs telega only at runtime.
completion_pin_dir="$(mktemp -d)"
trap 'rm -rf "${psa_dir}" "${awqat_dir}" "${completion_pin_dir}"' EXIT
for pkg_spec in vertico orderless marginalia telega-org; do
    pin="${HERE}/app/pins/${pkg_spec}.txt"
    [ -f "${pin}" ] || { echo "error: ${pin} missing" >&2; exit 1; }
    pin_repo="$(sed -n 's/^repo=//p' "${pin}")"
    pin_commit="$(sed -n 's/^commit=//p' "${pin}")"
    [ -n "${pin_repo}" ] && [ -n "${pin_commit}" ] || {
        echo "error: ${pkg_spec} pin incomplete" >&2; exit 1; }
    pin_dir="${completion_pin_dir}/${pkg_spec}"
    mkdir -p "${pin_dir}"
    git init -q "${pin_dir}"
    git -C "${pin_dir}" remote add origin "${pin_repo}"
    git -C "${pin_dir}" fetch --depth 1 origin "${pin_commit}"
    git -C "${pin_dir}" checkout -q FETCH_HEAD
    [ -s "${pin_dir}/${pkg_spec}.el" ] || {
        echo "error: ${pkg_spec}.el empty at the pin (drift?)" >&2; exit 1; }
    cp "${pin_dir}/${pkg_spec}.el" "${site_lisp}/"
    # Content drift gates: each bundled EL must actually be its package.
    grep -q "${pkg_spec}" "${site_lisp}/${pkg_spec}.el" || {
        echo "error: bundled ${pkg_spec}.el does not mention ${pkg_spec} (wrong file at the pin?)" >&2; exit 1; }
done

# ------------------------------------------------------------- lark-cli pin
# The official Lark CLI, a static linux-arm64 Go binary, bundled in
# the pack (Owner order, Discord 2026-12-11: "bundle lark-cli with
# Khalidmacs Android") so `lark-org' route `cli' works offline from
# first boot: personal/khalid-comm.el installs it into $PREFIX/bin
# (khalidmacs-lark-cli-install-from-pack) and `lark-org-cli-login'
# finishes the one-time auth.  Other arches fall back to M-x
# lark-org-cli-install (the in-Emacs downloader).
lark_pin="${HERE}/app/pins/lark-cli.txt"
[ -f "${lark_pin}" ] || { echo "error: ${lark_pin} missing" >&2; exit 1; }
lark_url="$(sed -n 's/^url=//p' "${lark_pin}")"
lark_sha256="$(sed -n 's/^sha256=//p' "${lark_pin}")"
[ -n "${lark_url}" ] && [ -n "${lark_sha256}" ] || {
    echo "error: lark-cli pin incomplete" >&2; exit 1; }
lark_dir="$(mktemp -d)"
trap 'rm -rf "${psa_dir}" "${awqat_dir}" "${completion_pin_dir}" "${lark_dir}"' EXIT
curl -fsSL --retry 3 "${lark_url}" -o "${lark_dir}/lark-cli.tar.gz"
printf '%s  %s\n' "${lark_sha256}" "${lark_dir}/lark-cli.tar.gz" | sha256sum -c - || {
    echo "error: lark-cli tarball sha256 mismatch (pin stale?)" >&2; exit 1; }
tar -xf "${lark_dir}/lark-cli.tar.gz" -C "${lark_dir}"
[ -s "${lark_dir}/lark-cli" ] || {
    echo "error: no lark-cli member inside the pinned tarball" >&2; exit 1; }
cp "${lark_dir}/lark-cli" "${site_lisp}/lark-cli"

# ------------------------------------------------------------ autofill label
# GONE as a patch (Owner order 2026-12-01): the base generates the
# label from -Papp.autofillLabel (emacshell >= v0.2.3); this repo's
# workflow passes "Khalidmacs Autofill".  Only the drift check
# remains: the pinned tree MUST generate the label as a resValue
# (a pin that predates the property would ship the wrong label).
af_gradle="${ES}/feature-autofill/build.gradle"
[ -f "${af_gradle}" ] || { echo "error: ${af_gradle} missing" >&2; exit 1; }
grep -q "autofillLabel" "${af_gradle}" \
    && grep -q "resValue 'string', 'autofill_service_label'" "${af_gradle}" || {
    echo "error: emacshell drift: the autofill label is no longer a -Papp.autofillLabel resValue (the pin predates v0.2.3?)" >&2; exit 1; }
[ ! -f "${ES}/feature-autofill/src/main/res/values/strings.xml" ] \
    || ! grep -q '<string name="autofill_service_label"' "${ES}/feature-autofill/src/main/res/values/strings.xml" || {
    echo "error: emacshell drift: a hardcoded autofill_service_label returned to strings.xml" >&2; exit 1; }

echo "Khalidmacs overlay applied to ${ES}:"
echo "  labels (via -Papp.labelBase=Khalidmacs): Khalidmacs (Termux) / Khalidmacs (Distro)"
echo "  app logo (via -Papp.iconName=khalidmacs_icon + icon res dir): the launcher icon is Khalidmacs's K"
echo "  autofill label (via -Papp.autofillLabel): Khalidmacs Autofill"
echo "  EmacsActivity rendering: android:hardwareAccelerated=\"false\""
echo "  site-lisp package: khalidmacs ($(ls -1 "${site_lisp}" | tr '\n' ' '))"
echo "  site-lisp package: password-store-android (pinned ${psa_commit:0:7})"
echo "  auto-load (via -Papp.autoLoadPacks=khalidmacs): base requires the pack at window-setup"
echo "  branding (pure Elisp, khalidmacs-early.el): no splash, first frame is *khalidmacs*"
