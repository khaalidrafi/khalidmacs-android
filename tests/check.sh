#!/usr/bin/env bash
# check.sh -- fast offline verification for khalidmacs-android.
# Validates shell scripts, Elisp byte-compilation (zero warnings),
# two-phase Android startup ordering (site-start -> window-setup-hook),
# standalone load resilience, missing/present font resilience, and
# zero startup :vc network fetches.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EMACS_BIN="${EMACS:-emacs}"

echo "==> 1. Shell syntax checks"
bash -n "${ROOT}/app/apply.sh"
bash -n "${ROOT}/.github/scripts/install-smoke.sh"
bash -n "${ROOT}/tests/check.sh"

echo "==> 1b. Launcher icon fixture (the app logo -- the Android app's icon itself, Owner order, Discord 2026-12-04)"
python3 - "$ROOT" <<'PY'
import pathlib, sys, xml.sax
root = pathlib.Path(sys.argv[1])
res = root / 'app' / 'icon' / 'res'
for rel in ['mipmap-anydpi/khalidmacs_icon.xml',
            'mipmap-anydpi-v26/khalidmacs_icon.xml',
            'drawable/khalidmacs_icon_foreground.xml',
            'drawable/khalidmacs_icon_monochrome.xml',
            'values/khalidmacs_icon_colors.xml']:
    f = res / rel
    if not f.is_file():
        sys.exit(f"error: launcher icon fixture incomplete: {f} missing")
    xml.sax.parse(str(f), xml.sax.ContentHandler())  # must be well-formed
for png in [res / 'drawable-nodpi' / 'khalidmacs_icon_art.png',
            root / 'app' / 'icon' / 'khalidmacs-logo.png']:
    if not png.is_file() or png.read_bytes()[:8] != b'\x89PNG\r\n\x1a\n':
        sys.exit(f"error: invalid or missing PNG logo asset: {png}")
wf = (root / '.github' / 'workflows' / 'khalidmacs.yml').read_text()
import re
m_wf = re.search(r"KHALIDMACS_VERSION: '([^']+)'", wf)
m_el = re.search(r'\(defvar khalidmacs-version "([^"]+)"',
                 (root / 'app' / 'khalidmacs.el').read_text())
if not (m_wf and m_el):
    sys.exit("error: KHALIDMACS_VERSION or khalidmacs-version not found")
if m_wf.group(1) != m_el.group(1):
    sys.exit(f"error: release-train drift: khalidmacs.yml says {m_wf.group(1)}"
             f" but app/khalidmacs.el says {m_el.group(1)}"
             " -- the dashboard header and the APK versionName must be one number")
for needle in ['branches: [ai/main, main]',
               '-Papp.iconName=khalidmacs_icon',
               '-Papp.iconDir=branding/icon/res',
               '@mipmap/khalidmacs_icon']:
    if needle not in wf:
        sys.exit(f"error: khalidmacs.yml missing expected wiring ({needle})")
app = (root / 'app' / 'apply.sh').read_text()
if 'app.iconName' not in app:
    sys.exit("error: apply.sh no longer drift-checks the app logo capability (app.iconName)")
if 'branding/icon/res' not in app:
    sys.exit("error: apply.sh no longer stages the icon res dir (branding/icon/res)")
print("launcher icon fixture: complete, well-formed, wired (apply.sh + workflow)")
PY

echo "==> 2. Static Elisp hygiene checks"
for f in barebones.el khalid-common.el khalid-shared.el app/khalidmacs.el khalidmacs-dashboard.el khalidmacs-early.el personal/khalid-keybindings.el personal/khalid-comm.el personal/khalid-llm.el personal/khalid-org.el; do
    if grep -qE ':vc[[:space:]]' "${ROOT}/${f}"; then
        echo "error: ${f} must not use :vc (fetches/clones at load or compile time)" >&2
        exit 1
    fi
done
if grep -qE "^[[:space:]]*\(require 'org\)" "${ROOT}/khalidmacs-pkgs.el"; then
    echo "error: khalidmacs-pkgs.el must not synchronously (require 'org) at top level" >&2
    exit 1
fi
grep -q 'file-name-directory (or load-file-name buffer-file-name)' "${ROOT}/khalid-common.el" \
    || { echo "error: khalid-common.el must load barebones relative to its directory" >&2; exit 1; }

command -v "${EMACS_BIN}" >/dev/null 2>&1 \
    || { echo "error: emacs binary not found (${EMACS_BIN})" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

echo "==> 3. Byte-compile all shipped Elisp cleanly (zero warnings)"
mkdir -p "${WORK}/compile"
cp "${ROOT}/barebones.el" "${ROOT}/khalid-common.el" "${ROOT}/khalidmacs-pkgs.el" "${ROOT}/app/khalidmacs.el" "${ROOT}/khalidmacs-dashboard.el" "${ROOT}/khalidmacs-early.el" "${ROOT}/early-init.el" "${WORK}/compile/"
# The personal config ELs ship in the pack too (Owner order, Discord
# 2026-12-05): they ride `use-package' (core since Emacs 29), so
# require it before compiling -- same law as the pack entry applies
# before loading them.
cp "${ROOT}/personal/khalid-keybindings.el" "${ROOT}/personal/khalid-comm.el" "${ROOT}/personal/khalid-llm.el" "${ROOT}/personal/khalid-org.el" "${WORK}/compile/"
"${EMACS_BIN}" -Q --batch -L "${WORK}/compile" \
    --eval '(setq byte-compile-error-on-warn t)' \
    --eval '(require '\''use-package)' \
    -f batch-byte-compile \
    "${WORK}/compile/barebones.el" \
    "${WORK}/compile/khalid-common.el" \
    "${WORK}/compile/khalidmacs-pkgs.el" \
    "${WORK}/compile/khalidmacs.el" \
    "${WORK}/compile/khalidmacs-dashboard.el" \
    "${WORK}/compile/khalidmacs-early.el" \
    "${WORK}/compile/khalid-keybindings.el" \
    "${WORK}/compile/khalid-comm.el" \
    "${WORK}/compile/khalid-llm.el" \
    "${WORK}/compile/khalid-org.el" \
    "${WORK}/compile/early-init.el"

echo "==> 3b. Dashboard renders today's agenda (the branded first screen)"
bash "${ROOT}/tests/dashboard-test.sh"

echo "==> 4. Simulate Android 2-phase startup (missing fonts, no git, trapped package-vc)"
mkdir -p "${WORK}/home1/.emacs.d/site-lisp/khalidmacs" "${WORK}/prefix1/bin"
cp "${ROOT}/barebones.el" "${ROOT}/khalid-common.el" "${ROOT}/khalidmacs-pkgs.el" "${ROOT}/app/khalidmacs.el" "${ROOT}/khalidmacs-dashboard.el" "${ROOT}/khalidmacs-early.el" "${ROOT}/khalid-shared.el" \
   "${WORK}/home1/.emacs.d/site-lisp/khalidmacs/"
# The personal config ELs (Owner order, Discord 2026-12-05: the app
# bundles the personal config): copied into the simulated site-lisp
# so the startup below actually LOADS them -- and the assertions
# then hold the entry to loading every one of them.
cp "${ROOT}/personal/khalid-keybindings.el" "${ROOT}/personal/khalid-comm.el" "${ROOT}/personal/khalid-llm.el" "${ROOT}/personal/khalid-org.el" \
   "${WORK}/home1/.emacs.d/site-lisp/khalidmacs/"
# The pinned org-awqat.el (the dashboard Salah engine), fetched at
# the pin exactly like the overlay does; a bumped pin that misses
# the Arabic Hijri formatter fails right here.
awqat_repo="$(sed -n 's/^repo=//p' "${ROOT}/app/pins/org-awqat.txt")"
awqat_commit="$(sed -n 's/^commit=//p' "${ROOT}/app/pins/org-awqat.txt")"
awqat_pin_dir="${WORK}/awqat-pin"
mkdir -p "${awqat_pin_dir}"
if git init -q "${awqat_pin_dir}" 2>/dev/null \
   && git -C "${awqat_pin_dir}" remote add origin "${awqat_repo}" 2>/dev/null \
   && git -C "${awqat_pin_dir}" fetch --depth 1 origin "${awqat_commit}" 2>/dev/null \
   && git -C "${awqat_pin_dir}" checkout -q FETCH_HEAD 2>/dev/null \
   && [ -s "${awqat_pin_dir}/org-awqat.el" ]; then
    cp "${awqat_pin_dir}/org-awqat.el" "${WORK}/home1/.emacs.d/site-lisp/khalidmacs/"
else
    echo "error: cannot fetch the pinned org-awqat for the startup simulation" >&2
    exit 1
fi
printf '#!/bin/sh\nexit 0\n' > "${WORK}/prefix1/bin/fish"
chmod +x "${WORK}/prefix1/bin/fish"

OUT1="$(HOME="${WORK}/home1" PREFIX="${WORK}/prefix1" "${EMACS_BIN}" -Q --batch \
    -L "${WORK}/home1/.emacs.d/site-lisp/khalidmacs" \
    --eval '(progn
      ;; Trap package-vc-install / clones: must NEVER run at startup.
      (defun package-vc-install (&rest _) (error "FORBIDDEN package-vc-install at startup"))
      (defun package-vc-install-selected-packages (&rest _) (error "FORBIDDEN package-vc-install-selected-packages"))
      ;; Pre-frame TTY state matching site-start.el at startup.el:1530.
      (defun display-graphic-p (&optional _) nil)
      (defun find-font (&rest _) nil)
      (defun font-spec (&rest args) args)
      (defun set-frame-font (&rest _) (error "Font not available"))
      (defun set-fontset-font (&rest _) (error "Fontset called with missing font"))
      (defun tool-bar-mode (&optional _) nil)
      (defun tool-bar-add-item (&rest _) (error "tool-bar-add-item before tool-bar-setup"))
      (defvar tool-bar-map nil)
      (defvar khalidmacs--test-after-init nil)
      ;; Phase 0: the base site-start loads the pack early EL
      ;; BEFORE user init (emacshell 733ab84+, Owner order
      ;; 2026-12-03: branding through EL, not Android code).
      (load "khalidmacs-early" nil t)
      (unless (and inhibit-startup-screen (functionp initial-buffer-choice))
        (error "khalidmacs-early did not set the branding variables"))
      ;; Phase 1: site-start requires khalidmacs while interactive (mocked).
      (let ((noninteractive nil)
            (after-init-time nil))
        (require (quote khalidmacs)))
      (when khalidmacs--setup-done
        (error "khalidmacs ran eagerly during site-start before window-setup-hook"))
      (when (featurep (quote org))
        (error "org loaded eagerly during site-start"))
      ;; Simulate init.el finishing and initial GUI frame appearing.
      (setq tool-bar-map (make-sparse-keymap))
      (setq after-init-time (current-time))
      (defun display-graphic-p (&optional _) t)
      (unless (fboundp (quote xw-defined-colors))
        (defun xw-defined-colors (&rest _) (quote ("black" "white"))))
      (let ((added-toolbar nil))
        (defun tool-bar-add-item (_icon _def key &rest _props)
          (setq added-toolbar key)
          (define-key tool-bar-map (vector key) (quote ignore)))
        (defun server-start (&rest _) nil)
        (let ((noninteractive nil))
          (run-hooks (quote window-setup-hook))
          ;; Loading khalid-common a second time (standalone init.el) must be idempotent.
          (load "khalid-common" nil t))
        (unless khalidmacs--setup-done
          (error "khalidmacs did not run on window-setup-hook"))
        (when khalidmacs--startup-error
          (error "khalidmacs startup error: %s" khalidmacs--startup-error))
        (unless added-toolbar
          (error "toolbar button was not added on GUI window-setup-hook"))
        (unless (string-suffix-p "/bin/fish" shell-file-name)
          (error "fish shell was not selected cleanly: %s" shell-file-name))
        (unless (featurep (quote khalidmacs-pkgs))
          (error "khalidmacs-pkgs not loaded"))
        ;; The personal config ELs (Owner order, Discord 2026-12-05):
        ;; every one of them must have LOADED (a silently skipped or
        ;; failed load would ship the personal config unbundled).
        (unless (and (featurep (quote khalid-keybindings))
                     (featurep (quote khalid-comm))
                     (featurep (quote khalid-llm))
                     (featurep (quote khalid-org)))
          (error "the bundled personal config did not fully load"))
        ;; And the leader machinery is live: a leader key khalid-keybindings
        ;; itself binds at load time (C-c b -- buffers).
        (unless (keymapp (keymap-lookup (current-global-map) "C-c b"))
          (error "the leader keymap was not set up"))
        ;; The branded first screen (Owner order 2026-12-02): the
        ;; dashboard buffer must exist and carry the banner after
        ;; window-setup.
        (unless (and (get-buffer "*khalidmacs*")
                     (with-current-buffer "*khalidmacs*"
                       (save-excursion
                         (goto-char (point-min))
                         (search-forward "Editor Macros" nil t))))
          (error "dashboard buffer missing or unbranded after window-setup"))
        ;; The dashboard must carry the Salah times (bundled
        ;; org-awqat), the Arabic Hijri date and the TODO section
        ;; (Owner order, Discord 2026-12-05).
        (with-current-buffer "*khalidmacs*"
          (save-excursion
            (goto-char (point-min))
            (unless (search-forward "Salah times" nil t)
              (error "dashboard Salah times section missing"))
            (goto-char (point-min))
            (unless (search-forward "Fajr" nil t)
              (error "dashboard prayer times not rendered"))
            (goto-char (point-min))
            (unless (search-forward "\u0647\u0640" nil t)
              (error "dashboard Hijri date not written in Arabic"))))
        ;; Ensure deferred org hook runs cleanly once org loads later.
        (require (quote org))
        (princ "PHASE2_ASSERTIONS_OK\n")))' 2>&1 || { echo "Emacs exited non-zero"; exit 1; })"

printf '%s\n' "${OUT1}"
printf '%s\n' "${OUT1}" | grep -qE '^KHALIDMACS_STARTUP_OK frame=gui buffer=\*khalidmacs\* error=none$' \
    || { echo "error: missing expected KHALIDMACS_STARTUP_OK line naming the dashboard buffer" >&2; exit 1; }
printf '%s\n' "${OUT1}" | grep -q 'PHASE2_ASSERTIONS_OK' \
    || { echo "error: phase 2 assertions did not complete" >&2; exit 1; }

echo "==> 5. Verify font application + duplicate barebones + overlay dry-run"
HOME="${WORK}/home1" "${EMACS_BIN}" -Q --batch \
    -L "${WORK}/home1/.emacs.d/site-lisp/khalidmacs" \
    --eval '(progn
      (let ((font-calls 0)
            (fontset-calls 0)
            (server-calls 0)
            (toolbar-calls 0))
        (defun display-graphic-p (&optional _) t)
      (unless (fboundp (quote xw-defined-colors))
        (defun xw-defined-colors (&rest _) (quote ("black" "white"))))
        (defun find-font (&rest _) t)
        (defun font-spec (&rest args) args)
        (defun set-frame-font (&rest _) (setq font-calls (1+ font-calls)))
        (defun set-fontset-font (&rest _) (setq fontset-calls (1+ fontset-calls)))
        (defun tool-bar-mode (&optional _) nil)
        (defvar tool-bar-map (make-sparse-keymap))
        (defun tool-bar-add-item (_icon _def key &rest _props)
          (setq toolbar-calls (1+ toolbar-calls))
          (define-key tool-bar-map (vector key) (quote ignore)))
        (defun server-start (&rest _) (setq server-calls (1+ server-calls)))
        (setq after-init-time (current-time))
        (makunbound (quote my-tab-btn))
        (let ((noninteractive nil))
          (load "khalid-common" nil t)
          (load "barebones" nil t))
        (unless (= font-calls 1)
          (error "expected 1 set-frame-font call, got %d" font-calls))
        (unless (= fontset-calls 5)
          (error "expected 5 set-fontset-font calls, got %d" fontset-calls))
        (unless (= server-calls 1)
          (error "expected 1 server-start call, got %d" server-calls))
        (unless (= toolbar-calls 1)
          (error "expected 1 tool-bar-add-item call, got %d" toolbar-calls))))'

echo "==> 5b. Verify standalone early-init.el preserves custom PREFIX and falls back"
CUSTOM_PREFIX="/data/data/tech.khalidrafi.khalidmacs.termux/files/usr"
PREFIX="${CUSTOM_PREFIX}" "${EMACS_BIN}" -Q --batch -l "${ROOT}/early-init.el" \
    --eval "(unless (string= (getenv \"PREFIX\") \"${CUSTOM_PREFIX}\") (error \"early-init overwrote PREFIX: %s\" (getenv \"PREFIX\")))"
env -u PREFIX "${EMACS_BIN}" -Q --batch -l "${ROOT}/early-init.el" \
    --eval "(unless (string= (getenv \"PREFIX\") \"/data/data/com.termux/files/usr\") (error \"early-init fallback PREFIX wrong: %s\" (getenv \"PREFIX\")))"

echo "==> 6. Offline overlay test on synthetic Emacshell tree"
MOCK_ES="${WORK}/mock_es"
MOCK_PSA="${WORK}/mock_psa"
mkdir -p \
    "${MOCK_ES}/app/src/main/res/values" \
    "${MOCK_ES}/app/src/emacshell/assets/emacshell/emacshell" \
    "${MOCK_ES}/emacs/src/main" \
    "${MOCK_ES}/feature-autofill/src/main/res/values" \
    "${MOCK_PSA}/scripts"

cat > "${MOCK_ES}/app/build.gradle" <<'EOF'
resValue 'string', 'application_name', "${labelBase} (Termux)"
// app.autoLoadPacks: the generated auto-load-packs control file
// app.iconName / app.iconDir: the app logo (the launcher icon) is
// a base personalization property pair (EMACSHELL_ICON_NAME below).
def launcherIconName = project.findProperty('app.iconName') ?: 'emacshell_icon'
manifestPlaceholders.EMACSHELL_ICON_NAME = launcherIconName
EOF
cat > "${MOCK_ES}/app/src/main/AndroidManifest.xml" <<'EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application
        android:icon="@mipmap/${EMACSHELL_ICON_NAME}"
        android:roundIcon="@mipmap/${EMACSHELL_ICON_NAME}" />
</manifest>
EOF
cat > "${MOCK_ES}/emacs/src/main/AndroidManifest.xml" <<'EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <application>
        <activity
            android:name="org.gnu.emacs.EmacsActivity"
            android:exported="true" />
    </application>
</manifest>
EOF
cat > "${MOCK_ES}/app/src/emacshell/assets/emacshell/emacshell/site-start.el" <<'EOF'
(require 'emacshell nil t)
(unless noninteractive
  (require 'emacshell-personalize nil t)
  (when (fboundp 'emacshell-personalize--load-early-packs)
    (emacshell-personalize--load-early-packs)))
EOF
cat > "${MOCK_ES}/app/src/emacshell/assets/emacshell/emacshell/emacshell-personalize.el" <<'EOF'
;;; emacshell-personalize.el --- auto-loaded config packs
(defun emacshell-personalize--load-early-packs ()
  (dolist (name nil)
    (load (concat name "-early.el") nil t)))
(provide 'emacshell-personalize)
EOF
cat > "${MOCK_ES}/feature-autofill/build.gradle" <<'EOF'
def autofillLabel = rootProject.findProperty('app.autofillLabel') ?: 'Emacshell Autofill'
resValue 'string', 'autofill_service_label', autofillLabel
EOF
cat > "${MOCK_ES}/feature-autofill/src/main/res/values/strings.xml" <<'EOF'
<resources>
    <!-- autofill_service_label is a resValue from -Papp.autofillLabel -->
</resources>
EOF

echo ';;; password-store-android.el' > "${MOCK_PSA}/password-store-android.el"
echo '#!/bin/sh' > "${MOCK_PSA}/scripts/pass-android"
echo '# README' > "${MOCK_PSA}/README.md"
git init -q "${MOCK_PSA}"
git -C "${MOCK_PSA}" config user.name test
git -C "${MOCK_PSA}" config user.email test@example.com
git -C "${MOCK_PSA}" add .
git -C "${MOCK_PSA}" commit -q -m "mock psa"
PSA_COMMIT="$(git -C "${MOCK_PSA}" rev-parse HEAD)"

MOCK_KM="${WORK}/mock_km"
cp -a "${ROOT}" "${MOCK_KM}"
printf 'repo=file://%s\ncommit=%s\n' "${MOCK_PSA}" "${PSA_COMMIT}" > "${MOCK_KM}/app/pins/password-store-android.txt"

# The completion + comm pin mocks (hermetic like psa, Owner order
# 2026-12-11): ONE local git repo holding the four single-EL
# packages (vertico, orderless, marginalia, telega-org) and a local
# tarball standing in for the lark-cli release asset.
MOCK_FLEET="${WORK}/mock_fleet"
mkdir -p "${MOCK_FLEET}"
printf ';;; vertico.el --- vertico completion UI (vertico-mode)\n' > "${MOCK_FLEET}/vertico.el"
printf ';;; orderless.el --- orderless completion style\n' > "${MOCK_FLEET}/orderless.el"
printf ';;; marginalia.el --- marginalia annotations (marginalia-mode)\n' > "${MOCK_FLEET}/marginalia.el"
printf ';;; telega-org.el --- telega-org chat list (telega-org-list)\n' > "${MOCK_FLEET}/telega-org.el"
git init -q "${MOCK_FLEET}"
git -C "${MOCK_FLEET}" config user.name test
git -C "${MOCK_FLEET}" config user.email test@example.com
git -C "${MOCK_FLEET}" add .
git -C "${MOCK_FLEET}" commit -q -m "mock completion fleet"
FLEET_COMMIT="$(git -C "${MOCK_FLEET}" rev-parse HEAD)"
for f in vertico orderless marginalia telega-org; do
    printf 'repo=file://%s\ncommit=%s\n' "${MOCK_FLEET}" "${FLEET_COMMIT}" > "${MOCK_KM}/app/pins/${f}.txt"
done
MOCK_LARK_DIR="${WORK}/mock_lark"
mkdir -p "${MOCK_LARK_DIR}"
printf '#!/system/bin/sh\necho mock lark-cli\n' > "${MOCK_LARK_DIR}/lark-cli"
LARK_TGZ="${WORK}/lark-cli-mock.tar.gz"
tar -czf "${LARK_TGZ}" -C "${MOCK_LARK_DIR}" lark-cli
LARK_SHA256="$(sha256sum "${LARK_TGZ}" | cut -d' ' -f1)"
printf 'url=file://%s\nversion=mock\nsha256=%s\n' "${LARK_TGZ}" "${LARK_SHA256}" > "${MOCK_KM}/app/pins/lark-cli.txt"

bash "${MOCK_KM}/app/apply.sh" "${MOCK_ES}"
# Running apply.sh a second time must remain idempotent.
bash "${MOCK_KM}/app/apply.sh" "${MOCK_ES}"
grep -q 'android:hardwareAccelerated="false"' "${MOCK_ES}/emacs/src/main/AndroidManifest.xml"
# The khalidmacs launcher icon (the app logo) is staged by the
# overlay into branding/icon/res -- the base's generic
# -Papp.iconName/-Papp.iconDir pair carries it into the build.
[ -f "${MOCK_ES}/branding/icon/res/mipmap-anydpi/khalidmacs_icon.xml" ]
[ -f "${MOCK_ES}/branding/icon/res/mipmap-anydpi-v26/khalidmacs_icon.xml" ]
[ -f "${MOCK_ES}/branding/icon/res/drawable/khalidmacs_icon_foreground.xml" ]
[ -f "${MOCK_ES}/branding/icon/res/drawable/khalidmacs_icon_monochrome.xml" ]
[ -f "${MOCK_ES}/branding/icon/res/drawable-nodpi/khalidmacs_icon_art.png" ]
[ -f "${MOCK_ES}/app/src/emacshell/assets/emacshell/khalidmacs/khalidmacs-logo.png" ]
grep -q '@color/khalidmacs_icon_background' "${MOCK_ES}/branding/icon/res/mipmap-anydpi/khalidmacs_icon.xml"
# The site-start patch is GONE (Owner order 2026-12-01): the base's
# auto-load packs require the entry pack at window-setup; the pinned
# tree's own site-start must stay untouched by the overlay.
[ "$(grep -c "khalidmacs" "${MOCK_ES}/app/src/emacshell/assets/emacshell/emacshell/site-start.el")" -eq 0 ]
# The config pack is bundled, its branding early EL with it, and
# the autofill strings.xml stays clean.
[ -f "${MOCK_ES}/app/src/emacshell/assets/emacshell/khalidmacs/khalidmacs.el" ]
[ -f "${MOCK_ES}/app/src/emacshell/assets/emacshell/khalidmacs/khalidmacs-early.el" ]
# The personal config ELs are bundled in the pack (Owner order,
# Discord 2026-12-05).
for f in khalid-keybindings khalid-comm khalid-llm khalid-org; do
    [ -f "${MOCK_ES}/app/src/emacshell/assets/emacshell/khalidmacs/${f}.el" ] \
        || { echo "error: ${f}.el not bundled into the pack" >&2; exit 1; }
done
# The completion + comm pins land in the pack from first boot (Owner
# order, Discord 2026-12-11): vertico, orderless, marginalia,
# telega-org and the lark-cli binary.
for f in vertico orderless marginalia telega-org; do
    [ -s "${MOCK_ES}/app/src/emacshell/assets/emacshell/khalidmacs/${f}.el" ] \
        || { echo "error: ${f}.el not bundled into the pack" >&2; exit 1; }
done
[ -s "${MOCK_ES}/app/src/emacshell/assets/emacshell/khalidmacs/lark-cli" ] \
    || { echo "error: lark-cli not bundled into the pack" >&2; exit 1; }
! grep -q '<string name="autofill_service_label"' "${MOCK_ES}/feature-autofill/src/main/res/values/strings.xml"

echo "check.sh: ALL CHECKS PASSED"
