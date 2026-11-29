#!/usr/bin/env bash
# apply.sh -- produce the Khalidmacs app tree from Emacshell.
#
# khalidmacs-android is CONFIGURATION FOR EMACSHELL and the builder of
# the Android app Khalidmacs (Owner order 2026-11-29): it takes the
# pinned Emacshell tree and patches it for the branding and
# personalization of Khalidmacs:
#
#   1. BRANDING: the termux flavor's app label is exactly "Khalidmacs"
#      (the personal app); the distro flavor keeps "Khalidmacs (Distro)"
#      so the two stay distinguishable side by side.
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
termux_strings="${ES}/app/src/termux/res/values/strings.xml"
sed -i 's|<string name="application_name">Khalidmacs (Termux)</string>|<string name="application_name">Khalidmacs</string>|' "${termux_strings}"
grep -q '<string name="application_name">Khalidmacs</string>' "${termux_strings}" || {
    echo "error: branding failed: ${termux_strings} does not carry the Khalidmacs label (Emacshell drift? re-derive the overlay)" >&2; exit 1; }
grep -q 'Khalidmacs (Distro)' "${ES}/app/src/distro/res/values/strings.xml" || {
    echo "error: distro label not found (Emacshell drift?)" >&2; exit 1; }

# ------------------------------------------------------------ .emacs.d bundle
site_lisp="${ES}/app/src/emacshell/assets/emacshell/khalidmacs"
mkdir -p "${site_lisp}"

# The fleet files, from THIS repo's root.
for f in barebones.el khalid-common.el khalidmacs-pkgs.el khalid-shared.el; do
    [ -f "${HERE}/${f}" ] || { echo "error: ${f} missing from the khalidmacs-android repo root" >&2; exit 1; }
    cp "${HERE}/${f}" "${site_lisp}/${f}"
done

# khalid-common loads barebones by an absolute Termux path
# ("~/emacs-android/barebones.el"); inside the APK the files are all
# in this site-lisp package, so load by name on the (already-correct)
# EMACSLOADPATH.
sed -i 's|(load "~/emacs-android/barebones.el")|(load "barebones" nil t)|' \
    "${site_lisp}/khalid-common.el"
grep -q '(load "barebones" nil t)' "${site_lisp}/khalid-common.el" || {
    echo "error: khalid-common.el no longer loads barebones the expected way (drift)" >&2; exit 1; }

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
echo "  label (termux): Khalidmacs; label (distro): Khalidmacs (Distro)"
echo "  autofill label: Khalidmacs Autofill"
echo "  site-lisp package: khalidmacs ($(ls -1 "${site_lisp}" | tr '\n' ' '))"
echo "  site-lisp package: password-store-android (pinned ${psa_commit:0:7})"
echo "  site-start: loads khalidmacs for interactive Emacsen"
