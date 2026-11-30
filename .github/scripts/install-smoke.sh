#!/bin/bash
# install-smoke.sh -- the khalidmacs APK installation + LAUNCH test.
#
# WHY (Owner orders, Discord #hq): "You don't have enough tests for
# khalidmacs app, and that's why you missed the installation bug.
# Please cover APK installation in your tests." (2026-11-30) -- covered
# below by installing every built APK.  And "Khalidmacs crashes at
# launch. Bruh, please test well!" (2026-11-30) -- the v0.1.1 release
# APKs INSTALLED fine but crashed the moment the Owner opened them,
# because no test ever LAUNCHED the app: installation proves the
# manifest and signature; only a launch exercises Application.onCreate,
# the Emacs native start, the bootstrap kick-off and the feature
# bridge.  Every APK is therefore also STARTED on the emulator below and
# the process must SURVIVE with no fatal crash in logcat.
#
# Invoked as ONE line by the android-emulator-runner action (its
# parseScript() runs every line of `script:` as its own sh -c, so
# shell state must live in this file, not across script lines -- the
# same trap Emacshell's emulator.yml documents from run 45244076439).
# bash (not POSIX sh) on purpose: the arithmetic and the loops are
# clearer than dash gymnastics.
#
# Logcat from every launch is written to launch-<flavor>.log next to
# this process's cwd, for the workflow's artifact upload step (success
# or failure -- a green gate still wants its logcat readable).
set -eux

# The artifacts preserve the build output paths (flavor/release/...),
# so the APKs land in nested directories under apks/ -- find, not glob.
# NOT a `while read` loop over a pipe: adb commands inside the loop
# body CONSUME the loop's stdin (the remaining APK list), so read hits
# EOF after the first iteration and the loop ends as a false green --
# exactly the bug that left the TERMUX flavor (the one the Owner
# actually uses) silently unlaunched in the first version of this
# gate. A for-loop over the pre-collected list cannot lose input.
found="$(find apks -name '*.apk' -type f | sort)"
[ -n "${found}" ] || { echo "::error::no APK artifacts to test"; exit 1; }
apk_count="$(printf '%s\n' "${found}" | wc -l)"
echo "testing ${apk_count} APK artifact(s)"
[ "${apk_count}" -ge 4 ] \
  || echo "::warning::fewer than 4 APK artifacts found; expected 4 (2 flavors x 2 ABIs)"

# The launcher activity is the merged manifest's single MAIN/LAUNCHER
# entry: GNU Emacs' EmacsActivity (Emacshell's own manifest moves every
# Termux launcher filter off it; see emacs/src/main/AndroidManifest.xml
# in the Emacshell tree).
LAUNCHER_ACTIVITY="org.gnu.emacs.EmacsActivity"

# How long a freshly started app has to prove it is alive (the first
# frame under ARM translation is slow), and how long to keep
# watching the WHOLE first boot afterwards.  The first boot does the
# bootstrap extraction (a minute+ under translation), then the full
# native Emacs start, then site-start.el loads the bundled config
# fleet (khalidmacs: barebones + common + pkgs).  A crash anywhere in
# that sequence is "crashes at launch" to the Owner -- so the gate
# must poll the process through the ENTIRE window, not just 30s of
# it, and only then judge (run 46303007724 proved 30s green while
# the real device died later in startup).
GRACE_SECS=90
WATCH_SECS=180

for apk in ${found}; do
  case "${apk}" in
    *termux*) pkg=tech.khalidrafi.khalidmacs.termux; flavor=termux ;;
    *distro*) pkg=tech.khalidrafi.khalidmacs.distro; flavor=distro ;;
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
  # ONE STORAGE ROOT PER APP (Owner report 2026-11-30: "the storage
  # appears twice.  Emacshell and Khalidmacs storage are duplicated"):
  # the merged app must expose exactly ONE documents provider -- two
  # exported DOCUMENTS_PROVIDERs show the storage twice in the system
  # Files app.  Assert it on the built artifact so a manifest regression
  # can never ship quietly.  (aapt2 is NOT aapt: 'dump xmltree' takes
  # the manifest as --file, not as a trailing positional -- run
  # 46374469325 printed the usage text instead, grep counted 0, and the
  # gate failed every APK before installing anything.)
  docs_roots="$("${ANDROID_HOME}/build-tools/35.0.0/aapt2" dump xmltree --file AndroidManifest.xml "${apk}" \
    | grep -c 'android.content.action.DOCUMENTS_PROVIDER' || true)"
  [ "${docs_roots}" -eq 1 ] \
    || { echo "::error::expected exactly ONE documents provider (one storage root per app), found ${docs_roots} in ${apk}"; exit 1; }
  echo "storage root check OK: exactly one documents provider in ${apk}"
  adb uninstall "${pkg}" >/dev/null 2>&1 || true
  adb install "${apk}"
  adb shell pm list packages | grep -q "${pkg}\$"
  if adb shell dumpsys package "${pkg}" | grep -q 'AutofillService'; then
    echo "autofill service present in ${apk}"
  else
    echo "::warning::no autofill service component in ${apk} (build without the autofill flag?)"
  fi
  echo "INSTALL OK: ${apk}"

  # --- LAUNCH gate: start the app and demand the process survive ------
  # Logcat is cleared first so the crash scan below sees only this
  # launch, not the install noise before it.
  adb logcat -c 2>/dev/null || true
  adb shell am start -W -n "${pkg}/${LAUNCHER_ACTIVITY}"
  deadline=$(( $(date +%s) + GRACE_SECS ))
  pid=""
  while [ "$(date +%s)" -lt "${deadline}" ]; do
    pid="$(adb shell pidof "${pkg}" | tr -d '\r' || true)"
    [ -n "${pid}" ] && break
    sleep 5
  done
  [ -n "${pid}" ] || { adb logcat -d > "launch-${flavor}.log" 2>/dev/null || true
    echo "::error::${pkg} never showed a live process within ${GRACE_SECS}s of launch (crashed at launch?)"; exit 1; }

  # Keep watching the WHOLE first boot: a crash can strike minutes
  # into startup -- native init, the bootstrap kick-off, or the
  # bundled Elisp config loading inside Emacs.  Poll the process
  # every 10s; any death inside the window fails the gate.
  deadline=$(( $(date +%s) + WATCH_SECS ))
  while [ "$(date +%s)" -lt "${deadline}" ]; do
    sleep 10
    pid2="$(adb shell pidof "${pkg}" | tr -d '\r' || true)"
    [ -n "${pid2}" ] \
      || { adb logcat -d > "launch-${flavor}.log" 2>/dev/null || true
           echo "::error::${pkg} process died during the ${WATCH_SECS}s first-boot watch (started as pid ${pid}); see the launch logcat artifact"
           exit 1; }
  done
  pid2="$(adb shell pidof "${pkg}" | tr -d '\r' || true)"
  adb logcat -d > "launch-${flavor}.log" 2>/dev/null || true
  [ -n "${pid2}" ] || { echo "::error::${pkg} process died at the end of the first-boot watch (pid was ${pid}); see the launch logcat artifact"; exit 1; }

  # Java + native crash markers, this package only.  The fatal-signal
  # scan matches the process NAME, not the pid (pid reuse under
  # translation is rare but the name is unambiguous).
  if grep -q 'FATAL EXCEPTION' "launch-${flavor}.log"; then
    echo "::error::FATAL EXCEPTION during the launch of ${pkg}; crash excerpt follows"
    grep -A 25 'FATAL EXCEPTION' "launch-${flavor}.log" | head -40 \
      | sed 's/^/logcat: /' || true
    exit 1
  fi
  if grep -q "Fatal signal.*(${pkg})" "launch-${flavor}.log"; then
    echo "::error::native fatal signal during the launch of ${pkg}; see the launch logcat artifact"
    exit 1
  fi

  # Stop the app between flavors so the next launch is a real
  # cold start, and the next APK's first-launch bootstrap runs.
  adb shell am force-stop "${pkg}" || true
  adb uninstall "${pkg}" || true
  echo "LAUNCH OK: ${apk} (pid ${pid} alive through the full ${WATCH_SECS}s first boot)"
done

echo "install-smoke: every produced APK installed AND launched; all processes survived"
