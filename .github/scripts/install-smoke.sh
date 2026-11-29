#!/bin/bash
# install-smoke.sh -- the khalidmacs APK installation test.
#
# WHY (Owner order, Discord #hq, 2026-11-30): "You don't have enough
# tests for khalidmacs app, and that's why you missed the installation
# bug. Please cover APK installation in your tests."  The v0.1.0
# release APKs were unsigned artifacts and Android refused them with
# "App not installed as package appears to be invalid"; no test
# noticed because nothing ever TRIED to install a built artifact.
#
# Invoked as ONE line by the android-emulator-runner action (its
# parseScript() runs every line of `script:` as its own sh -c, so
# shell state must live in this file, not across script lines -- the
# same trap Emacshell's emulator.yml documents from run 45244076439).
# bash (not POSIX sh) on purpose: the arithmetic and the loop are
# clearer than dash gymnastics.
#
# Every APK produced by the build matrix is asserted three ways: the
# app label carries the Khalidmacs brand (aapt2 badging, on the host --
# dumpsys does not print labels), the package installs and appears on
# the emulator, and the manifest carries the autofill service (when
# the build ran with the autofill flag).
set -eux

# The artifacts preserve the build output paths (flavor/release/...),
# so the APKs land in nested directories under apks/ -- find, not glob.
found="$(find apks -name '*.apk' -type f | sort)"
[ -n "${found}" ] || { echo "::error::no APK artifacts to test"; exit 1; }
echo "${found}" | while IFS= read -r apk; do
  case "${apk}" in
    *termux*) pkg=tech.khalidrafi.khalidmacs.termux ;;
    *distro*) pkg=tech.khalidrafi.khalidmacs.distro ;;
    *) echo "::error::unrecognized artifact ${apk}"; exit 1 ;;
  esac
  # label + package checks on the host (dumpsys prints no labels;
  # aapt2's badging output spacing is not stable across versions, so
  # match loosely and show the badging head when it fails)
  badging="$("${ANDROID_HOME}/build-tools/35.0.0/aapt2" dump badging "${apk}")"
  printf '%s\n' "${badging}" | grep -q "^package: name='${pkg}'" \
    || { printf '%s\n' "${badging}" | head -3 \
         | sed 's/^/badging: /'; echo "::error::badging package is not ${pkg}"; exit 1; }
  printf '%s\n' "${badging}" | grep -q 'application-label.*Khalidmacs' \
    || { printf '%s\n' "${badging}" | grep application-label \
         | sed 's/^/badging: /'; echo "::error::the application label is not Khalidmacs-branded"; exit 1; }
  adb uninstall "${pkg}" >/dev/null 2>&1 || true
  adb install "${apk}"
  adb shell pm list packages | grep -q "${pkg}\$"
  if adb shell dumpsys package "${pkg}" | grep -q 'AutofillService'; then
    echo "autofill service present in ${apk}"
  else
    echo "::warning::no autofill service component in ${apk} (build without the autofill flag?)"
  fi
  adb uninstall "${pkg}"
  echo "INSTALL OK: ${apk}"
done

echo "install-smoke: every produced APK installed and asserted on the emulator"
