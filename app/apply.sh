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
#      autofill service label is rebranded here (see below).  No
#      emacshell file is patched for the app labels.
#   2. .emacs.d BUNDLE: this repo's config files (barebones.el,
#      khalid-common.el, khalidmacs-pkgs.el, khalid-shared.el) become
#      the `khalidmacs' site-lisp package inside the APK (Emacshell's
#      dynamic discovery installs every directory under assets/
#      emacshell/ to ~/.emacs.d/site-lisp/<name>/ and puts it on
#      EMACSLOADPATH), and Emacshell's site-start.el additionally
#      loads the config for every INTERACTIVE Emacs -- so the personal
#      config reaches even installs whose first-boot init.el predates
#      it.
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
# The app labels come from the -Papp.labelBase GRADLE PROPERTY now
# (emacshell 948fe9b: its own flavor strings.xml overrides are gone,
# per the Owner order that NOTHING personalized lives in emacshell --
# each flavor injects application_name via resValue from the
# property).  This workflow passes -Papp.labelBase=Khalidmacs at
# assemble time, producing the labels "Khalidmacs (Termux)" /
# "Khalidmacs (Distro)"; no emacshell file is touched for branding.
# The install-smoke gate asserts the badging label matches
# 'application-label.*Khalidmacs' -- both flavors satisfy it.
if grep -q 'name="application_name"' \
      "${ES}/app/src/main/res/values/strings.xml" 2>/dev/null; then
    echo "error: branding drift: emacshell's main strings.xml defines application_name again (should be resValue-only from -Papp.labelBase)" >&2; exit 1; fi
grep -q "resValue 'string', 'application_name', \"\${labelBase} (Termux)\"" \
    "${ES}/app/build.gradle" || {
    echo "error: branding drift: app/build.gradle no longer derives the flavor labels from -Papp.labelBase (re-derive the overlay)" >&2; exit 1; }

# ------------------------------------------------------------ .emacs.d bundle
site_lisp="${ES}/app/src/emacshell/assets/emacshell/khalidmacs"
mkdir -p "${site_lisp}"

# The fleet files, from THIS repo's root.
for f in barebones.el khalid-common.el khalidmacs-pkgs.el khalid-shared.el; do
    [ -f "${HERE}/${f}" ] || { echo "error: ${f} missing from the khalidmacs-android repo root" >&2; exit 1; }
    cp "${HERE}/${f}" "${site_lisp}/${f}"
done

# khalid-common.el loads barebones.el RELATIVE TO ITS OWN DIRECTORY
# (install-location-agnostic: works standalone at ~/emacs-android and
# inside the site-lisp package alike), so no build-time rewrite is
# needed anymore -- the file is copied verbatim.  The load must stay
# dir-relative; a loud check below catches a regression to an
# absolute path.
grep -q 'file-name-directory (or load-file-name buffer-file-name)' \
    "${site_lisp}/khalid-common.el" || {
    echo "error: khalid-common.el no longer loads barebones dir-relatively (drift)" >&2; exit 1; }

# The package entry point: defines the prefix helpers and loads the
# fleet (guarded, batch-safe).
cp "${HERE}/app/khalidmacs.el" "${site_lisp}/khalidmacs.el"

# Wire it into every interactive session: Emacshell's site-start
# loads for EVERY Emacs the app starts, on every install.
site_start="${ES}/app/src/emacshell/assets/emacshell/emacshell/site-start.el"
cat >> "${site_start}" <<'EOF'

;; khalidmacs-android build: the bundled personal config.  Interactive
;; sessions only -- the config sets up fonts, the package fleet and
;; UI state and must stay out of `emacs --batch'.
(unless noninteractive (require 'khalidmacs nil t))
EOF
grep -q "require 'khalidmacs" "${site_start}" || {
    echo "error: site-start wiring failed" >&2; exit 1; }

# --------------------------------------------------- password-store-android
# The Owner's purpose (2026-11-30): passwords from the password-store
# pkg autofill OUTSIDE Emacs. The autofill PROVIDER is Emacshell's
# feature-autofill (built via the autofill flag this workflow passes);
# the Emacs-side manager pkg lives in its OWN repo (no-bundling law)
# and the personal build bundles it at a pin: the Elisp (auth-source-
# pass enablement + the feature-bridge wrappers) and the pass-android
# CLI.
psa_pin="${HERE}/app/pins/password-store-android.txt"
[ -f "${psa_pin}" ] || { echo "error: ${psa_pin} missing" >&2; exit 1; }
psa_repo="$(sed -n 's/^repo=//p' "${psa_pin}")"
psa_commit="$(sed -n 's/^commit=//p' "${psa_pin}")"
[ -n "${psa_repo}" ] && [ -n "${psa_commit}" ] || {
    echo "error: password-store-android pin incomplete" >&2; exit 1; }
psa_dir="$(mktemp -d)"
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

# ------------------------------------------------------------ autofill label
# The feature's neutral label becomes Khalidmacs' own (the service
# lists as "Khalidmacs Autofill" under Settings > Autofill service).
af_strings="${ES}/feature-autofill/src/main/res/values/strings.xml"
if grep -q '<string name="autofill_service_label">Emacshell Autofill</string>' "${af_strings}"; then
    sed -i 's|<string name="autofill_service_label">Emacshell Autofill</string>|<string name="autofill_service_label">Khalidmacs Autofill</string>|' "${af_strings}"
fi
grep -q '<string name="autofill_service_label">Khalidmacs Autofill</string>' "${af_strings}" || {
    echo "error: autofill label rebrand failed (Emacshell drift?)" >&2; exit 1; }

echo "Khalidmacs overlay applied to ${ES}:"
echo "  labels (via -Papp.labelBase=Khalidmacs): Khalidmacs (Termux) / Khalidmacs (Distro)"
echo "  autofill label: Khalidmacs Autofill"
echo "  site-lisp package: khalidmacs ($(ls -1 "${site_lisp}" | tr '\n' ' '))"
echo "  site-lisp package: password-store-android (pinned ${psa_commit:0:7})"
echo "  site-start: loads khalidmacs for interactive Emacsen"
