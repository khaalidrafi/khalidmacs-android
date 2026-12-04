#!/bin/bash
# install-smoke.sh -- install, launch, and verify Emacs buffer readiness
# on BOTH cold first boot and warm second launch for every produced APK.
#
# Release APKs are non-debuggable (`debuggable=false`), so diagnostics
# come from:
#   - logcat (`TermuxInstaller`, `DistroRootfsStager`, and
#     `android_run_debug_thread` carrying `KHALIDMACS_STARTUP_OK ...`),
#   - `dumpsys activity services` (EmacsService alive),
#   - `dumpsys window displays` + `dumpsys activity activities`
#     (`EmacsActivity` focused/resumed on top, no system crash/ANR dialog),
#   - `uiautomator dump` when UI transitions settle (asserts app hierarchy
#     and zero crash/ANR dialogs),
#   - `input keyevent 62` (live keystroke sent into the Emacs buffer).
set -eux

found="$(find apks -name '*.apk' -type f | sort)"
[ -n "${found}" ] || { echo "::error::no APK artifacts to test"; exit 1; }
# Termux flavors FIRST (the flavor the Owner actually uses -- its
# result must never be masked by a distro-only stall), distro after.
found="$(printf '%s\n' "${found}" | grep '/termux/' || true; printf '%s\n' "${found}" | grep '/distro/' || true)"
apk_count="$(printf '%s\n' "${found}" | wc -l)"
echo "testing ${apk_count} APK artifact(s)"
[ "${apk_count}" -ge 4 ] \
  || echo "::warning::fewer than 4 APK artifacts found; expected 4 (2 flavors x 2 ABIs)"

AAPT2="${ANDROID_HOME}/build-tools/35.0.0/aapt2"
LAUNCHER_ACTIVITY="org.gnu.emacs.EmacsActivity"

# Per-flavor cold-boot budgets.  The distro flavor stages a 126MB
# Alpine rootfs on top of the bootstrap under emulator ARM
# translation (run 46608969668: bootstrap done in 20s, rootfs
# extraction still running 223s in, dump alone 21s) -- it gets the
# long budget.  The termux flavor needs none of that.
COLD_WAIT_SECS_TERMUX=300
COLD_WAIT_SECS_DISTRO=600
COLD_SETTLE_SECS=45
WARM_WAIT_SECS=90
WARM_SETTLE_SECS=30

check_no_crashes() {
  local logfile="$1"
  local pkg="$2"
  if grep -q 'FATAL EXCEPTION' "${logfile}"; then
    echo "::error::FATAL EXCEPTION during run of ${pkg}; crash excerpt:"
    grep -A 25 'FATAL EXCEPTION' "${logfile}" | head -40 | sed 's/^/logcat: /' || true
    return 1
  fi
  if grep -q "Fatal signal.*(${pkg})" "${logfile}"; then
    echo "::error::native fatal signal for ${pkg}; excerpt:"
    grep -B 3 -A 25 "Fatal signal.*(${pkg})" "${logfile}" | head -40 | sed 's/^/logcat: /' || true
    return 1
  fi
  if grep -q "ANR in ${pkg}" "${logfile}"; then
    echo "::error::ANR detected for ${pkg}; excerpt:"
    grep -A 20 "ANR in ${pkg}" "${logfile}" | head -30 | sed 's/^/logcat: /' || true
    return 1
  fi
  return 0
}

verify_startup_marker() {
  local logfile="$1"
  local pkg="$2"
  local line
  line="$(grep 'KHALIDMACS_STARTUP_OK' "${logfile}" | tail -n1 | tr -d '\r' || true)"
  [ -n "${line}" ] || {
    echo "::error::missing KHALIDMACS_STARTUP_OK readiness line for ${pkg}"
    return 1
  }
  echo "readiness marker (${pkg}): ${line}"
  printf '%s\n' "${line}" | grep -q 'frame=gui' || {
    echo "::error::${pkg} did not start a GUI frame (${line})"
    return 1
  }
  printf '%s\n' "${line}" | grep -q 'error=none' || {
    echo "::error::${pkg} reported Lisp startup error (${line})"
    return 1
  }
  if printf '%s\n' "${line}" | grep -qE 'buffer=(\*Backtrace\*|\*Warnings\*|none)( |$)'; then
    echo "::error::${pkg} landed in unexpected buffer (${line})"
    return 1
  fi
  return 0
}

# Best-effort NATIVE backtrace of the app process, for the failure
# class where the process lives but never reaches the startup marker
# (run 46635327968: bootstrap installed, dump loaded, fonts
# enumerated, then the Emacs main thread went silent for 300+s -- no
# crash, no ANR, nothing to grep).  debuggerd names the exact native
# frames the Emacs thread is stuck in.  The github emulator images
# are google_apis builds, so adb root works; every step is best-effort
# so a non-rootable image never masks the original failure.
dump_native_backtrace() {
  local pkg="$1"
  local pid="$2"
  local out="backtrace-${pkg}.txt"
  adb root >/dev/null 2>&1 || true
  sleep 3
  adb wait-for-device >/dev/null 2>&1 || true
  adb shell debuggerd -b "${pid}" > "${out}" 2>&1 || true
  if [ -s "${out}" ]; then
    echo "--- native backtraces (${pkg} pid ${pid}) ---"
    cat "${out}"
  else
    echo "--- native backtrace unavailable (non-rootable image?) for ${pkg} pid ${pid} ---"
    rm -f "${out}"
  fi
}

verify_window_and_service() {
  local pkg="$1"
  local tag="$2"
  local phase="$3"
  local dump_file="dumpsys-${tag}-${phase}.txt"
  local ui_file="ui-${tag}-${phase}.xml"

  {
    echo "=== dumpsys activity services ${pkg} ==="
    adb shell dumpsys activity services "${pkg}" 2>&1 || true
    echo "=== dumpsys window displays ==="
    adb shell dumpsys window displays 2>&1 | grep -E 'mCurrentFocus|mFocusedApp|mHoldScreenWindow' || true
    echo "=== dumpsys activity activities ==="
    adb shell dumpsys activity activities 2>&1 | grep -E 'ResumedActivity|topResumedActivity|mFocusedApp' || true
  } > "${dump_file}"

  grep -qE "ServiceRecord\{.*${pkg}/org\.gnu\.emacs\.EmacsService" "${dump_file}" || {
    echo "::error::EmacsService not active for ${pkg} (${phase}); see ${dump_file}"
    cat "${dump_file}"
    return 1
  }

  # Scope crash/ANR dialog detection to THIS app (run 47263532406:
  # the emulator's own nexuslauncher ANR'd on the x86 image and the
  # unscoped grep failed a HEALTHY khalidmacs launch -- app marker
  # printed, activity resumed, service foreground).  A dialog window
  # title names the offending app ("Application Not Responding:
  # <pkg>" / "<pkg> has stopped"), so only fail when the phrase
  # names THIS app; another app's ANR is an emulator flake, not a
  # khalidmacs regression.
  if grep -qiE "(Application Not Responding:|has stopped|keeps stopping|isn.t responding)[^=]*${pkg}|${pkg}[^=]*(has stopped|keeps stopping|isn.t responding)" "${dump_file}"; then
    echo "::error::system crash/ANR dialog for ${pkg} detected in ${dump_file}"
    cat "${dump_file}"
    return 1
  fi

  if ! grep -qE "(mCurrentFocus|mFocusedApp|topResumedActivity|ResumedActivity).*${pkg}/org\.gnu\.emacs\.EmacsActivity" "${dump_file}"; then
    echo "::error::EmacsActivity is not top/focused window for ${pkg} (${phase}); see ${dump_file}"
    cat "${dump_file}"
    return 1
  fi

  # Best-effort UI hierarchy dump (cursor blink can occasionally delay UiAutomation idle,
  # so retry once; whenever captured, assert our package is displayed without system dialogs).
  adb shell rm -f /data/local/tmp/ui.xml >/dev/null 2>&1 || true
  if ! adb shell uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1; then
    sleep 2
    adb shell uiautomator dump /data/local/tmp/ui.xml >/dev/null 2>&1 || true
  fi
  if adb pull /data/local/tmp/ui.xml "${ui_file}" >/dev/null 2>&1; then
    if grep -qiE 'keeps stopping|isn.t responding|Close app' "${ui_file}"; then
      echo "::error::UI hierarchy shows crash/ANR dialog (${ui_file})"
      cat "${ui_file}"
      return 1
    fi
    if ! grep -q "package=\"${pkg}\"" "${ui_file}"; then
      echo "::error::UI hierarchy does not belong to ${pkg} (${ui_file})"
      cat "${ui_file}"
      return 1
    fi
    echo "UI hierarchy verified (${ui_file}): ${pkg} window visible"
  else
    echo "note: uiautomator dump skipped due to busy draw loop; dumpsys confirmed EmacsActivity focus"
  fi
  return 0
}

watch_pid_stable() {
  local pkg="$1"
  local expected_pid="$2"
  local secs="$3"
  local logfile="$4"
  local elapsed=0
  while [ "${elapsed}" -lt "${secs}" ]; do
    sleep 10
    elapsed=$((elapsed + 10))
    adb logcat -d > "${logfile}" 2>/dev/null || true
    check_no_crashes "${logfile}" "${pkg}" || return 1
    local cur_pid
    cur_pid="$(adb shell pidof "${pkg}" | tr -d '\r' || true)"
    if [ -z "${cur_pid}" ]; then
      echo "::error::${pkg} died during ${secs}s stability watch (expected pid ${expected_pid})"
      return 1
    fi
    if [ "${cur_pid}" != "${expected_pid}" ]; then
      echo "::error::${pkg} restarted unexpectedly during stability watch (was ${expected_pid}, now ${cur_pid})"
      return 1
    fi
  done
  return 0
}

apk_idx=0
for apk in ${found}; do
  apk_idx=$((apk_idx + 1))
  case "${apk}" in
    *termux*) pkg=tech.khalidrafi.khalidmacs.termux; flavor=termux ;;
    *distro*) pkg=tech.khalidrafi.khalidmacs.distro; flavor=distro ;;
    *) echo "::error::unrecognized artifact ${apk}"; exit 1 ;;
  esac

  badging="$("${AAPT2}" dump badging "${apk}")"
  printf '%s\n' "${badging}" | grep -q "^package: name='${pkg}'" \
    || { printf '%s\n' "${badging}" | head -3 | sed 's/^/badging: /'; echo "::error::badging package is not ${pkg}"; exit 1; }
  printf '%s\n' "${badging}" | grep -q 'application-label.*Khalidmacs' \
    || { printf '%s\n' "${badging}" | grep application-label | sed 's/^/badging: /'; echo "::error::the application label is not Khalidmacs-branded"; exit 1; }

  ver_name="$(printf '%s\n' "${badging}" | sed -n "s/^.*versionName='\([^']*\)'.*/\1/p" | head -n1 || true)"
  echo "APK versionName: ${ver_name:-unknown}"
  sdk_ver="$(printf '%s\n' "${badging}" | sed -n "s/^.*sdkVersion:'\([^']*\)'.*/\1/p" | head -n1 || true)"
  sdk_ver="${sdk_ver:-unknown}"
  tag="${flavor}-sdk${sdk_ver}-${apk_idx}"
  cold_log="launch-${tag}-cold.log"
  warm_log="launch-${tag}-warm.log"

  xmltree="$("${AAPT2}" dump xmltree --file AndroidManifest.xml "${apk}")"
  docs_roots="$(printf '%s\n' "${xmltree}" | grep -c 'android.content.action.DOCUMENTS_PROVIDER' || true)"
  [ "${docs_roots}" -eq 1 ] \
    || { echo "::error::expected exactly ONE documents provider, found ${docs_roots} in ${apk}"; exit 1; }

  printf '%s\n' "${xmltree}" | python3 -c '
import re, sys
lines = sys.stdin.read().splitlines()
for i, line in enumerate(lines):
    if "org.gnu.emacs.EmacsActivity" in line and ":name" in line:
        act_indent = 0
        for k in range(i, -1, -1):
            m = re.match(r"^(\s*)E: activity\b", lines[k])
            if m:
                act_indent = len(m.group(1))
                break
        block = []
        for j in range(i, len(lines)):
            m2 = re.match(r"^(\s*)E: ", lines[j])
            if m2 and len(m2.group(1)) <= act_indent and j > i:
                break
            block.append(lines[j])
        joined = "\n".join(block)
        if "hardwareAccelerated" in joined and "=false" in joined:
            sys.exit(0)
        sys.exit(1)
sys.exit(1)
' || { echo "::error::EmacsActivity in ${apk} is missing android:hardwareAccelerated=\"false\""; exit 1; }

  adb uninstall "${pkg}" >/dev/null 2>&1 || true
  adb install "${apk}"
  adb shell pm list packages | grep -q "${pkg}\$"
  if adb shell dumpsys package "${pkg}" | grep -q 'AutofillService'; then
    echo "autofill service present in ${apk}"
  else
    echo "::warning::no autofill service component in ${apk} (build without the autofill flag?)"
  fi
  echo "INSTALL OK: ${apk} (tag ${tag})"

  # --- PHASE 1: Cold first boot + bootstrap + Emacs GUI buffer ready ---
  adb logcat -c 2>/dev/null || true
  adb shell am start -W -n "${pkg}/${LAUNCHER_ACTIVITY}"

  case "${flavor}" in
    termux) COLD_WAIT_SECS=${COLD_WAIT_SECS_TERMUX} ;;
    distro) COLD_WAIT_SECS=${COLD_WAIT_SECS_DISTRO} ;;
  esac
  deadline=$(( $(date +%s) + COLD_WAIT_SECS ))
  cold_pid=""
  seen_pid=""
  cold_ready=0
  while [ "$(date +%s)" -lt "${deadline}" ]; do
    adb logcat -d > "${cold_log}" 2>/dev/null || true
    check_no_crashes "${cold_log}" "${pkg}" || exit 1
    cold_pid="$(adb shell pidof "${pkg}" | tr -d '\r' || true)"
    if [ -n "${cold_pid}" ]; then
      seen_pid="${cold_pid}"
    elif [ -n "${seen_pid}" ]; then
      echo "::error::${pkg} died during cold boot (started as pid ${seen_pid})"
      exit 1
    fi
    if [ -n "${cold_pid}" ] \
       && grep -q 'Bootstrap packages installed successfully' "${cold_log}" \
       && grep -q 'KHALIDMACS_STARTUP_OK' "${cold_log}"; then
      cold_ready=1
      break
    fi
    sleep 5
  done

  [ "${cold_ready}" -eq 1 ] || {
    adb logcat -d > "${cold_log}" 2>/dev/null || true
    echo "::error::${pkg} failed to reach Emacs GUI ready state within ${COLD_WAIT_SECS}s on cold boot"
    # Diagnosable timeout: what the Emacs thread last did, where the
    # (async) distro rootfs staging stands, and the native frames the
    # Emacs thread is stuck in (run 46635327968 was silent for 300+s
    # with nothing to grep).
    echo "--- last android_run_debug_thread lines ---"
    grep 'android_run_debug_thread' "${cold_log}" | tail -n 5 | sed 's/^/logcat: /' || true
    echo "--- rootfs staging lines ---"
    grep 'EmacshellRootfs' "${cold_log}" | tail -n 5 | sed 's/^/logcat: /' || true
    [ -n "${cold_pid}" ] && dump_native_backtrace "${pkg}" "${cold_pid}"
    tail -n 60 "${cold_log}" || true
    exit 1
  }

  verify_startup_marker "${cold_log}" "${pkg}" || exit 1
  if [ "${flavor}" = "distro" ]; then
    # The staging logger's tag is Termux:EmacshellRootfs (the logcat
    # tag is EmacshellRootfs, the class name is DistroRootfsStager).
    if grep -qE 'EmacshellRootfs.*(FileNotFoundException|Failed to stage)' "${cold_log}"; then
      echo "::error::DistroRootfsStager failed during cold boot of ${pkg}"
      grep -C 3 'EmacshellRootfs' "${cold_log}" || true
      exit 1
    fi
  fi

  # Send spacebar into the live Emacs buffer, then verify GUI window + service + stability.
  adb shell input keyevent 62 >/dev/null 2>&1 || true
  watch_pid_stable "${pkg}" "${cold_pid}" "${COLD_SETTLE_SECS}" "${cold_log}" || exit 1
  verify_window_and_service "${pkg}" "${tag}" "cold" || exit 1
  echo "COLD LAUNCH OK: ${apk} (pid ${cold_pid} stayed alive and focused)"

  # --- PHASE 2: Warm second launch (existing files/ + usr/) ---
  adb shell am force-stop "${pkg}" || true
  sleep 3
  adb logcat -c 2>/dev/null || true
  adb shell am start -W -n "${pkg}/${LAUNCHER_ACTIVITY}"

  deadline=$(( $(date +%s) + WARM_WAIT_SECS ))
  warm_pid=""
  warm_seen=""
  warm_ready=0
  while [ "$(date +%s)" -lt "${deadline}" ]; do
    adb logcat -d > "${warm_log}" 2>/dev/null || true
    check_no_crashes "${warm_log}" "${pkg}" || exit 1
    warm_pid="$(adb shell pidof "${pkg}" | tr -d '\r' || true)"
    if [ -n "${warm_pid}" ]; then
      warm_seen="${warm_pid}"
    elif [ -n "${warm_seen}" ]; then
      echo "::error::${pkg} died during warm launch (started as pid ${warm_seen})"
      exit 1
    fi
    if [ -n "${warm_pid}" ] && grep -q 'KHALIDMACS_STARTUP_OK' "${warm_log}"; then
      warm_ready=1
      break
    fi
    sleep 3
  done

  [ "${warm_ready}" -eq 1 ] || {
    adb logcat -d > "${warm_log}" 2>/dev/null || true
    echo "::error::${pkg} failed to reach Emacs GUI ready state within ${WARM_WAIT_SECS}s on warm launch"
    [ -n "${warm_pid}" ] && dump_native_backtrace "${pkg}" "${warm_pid}"
    tail -n 60 "${warm_log}" || true
    exit 1
  }

  verify_startup_marker "${warm_log}" "${pkg}" || exit 1
  adb shell input keyevent 62 >/dev/null 2>&1 || true
  watch_pid_stable "${pkg}" "${warm_pid}" "${WARM_SETTLE_SECS}" "${warm_log}" || exit 1
  verify_window_and_service "${pkg}" "${tag}" "warm" || exit 1
  echo "WARM LAUNCH OK: ${apk} (pid ${warm_pid} stayed alive and focused)"

  adb shell am force-stop "${pkg}" || true
  adb uninstall "${pkg}" || true
done

echo "install-smoke: every produced APK passed cold & warm GUI buffer launch verification"
