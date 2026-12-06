;;; khalidmacs.el --- the bundled .emacs.d entry (Khalidmacs app)  -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later

;; Installed by the khalidmacs-android build (app/apply.sh) as the
;; `khalidmacs' site-lisp package: the config files from this repo
;; (barebones.el, khalid-common.el, khalidmacs-pkgs.el,
;; khalid-shared.el, the personal/ config ELs) live in the SAME
;; directory, and Emacshell's site-start requires THIS file for every
;; interactive Emacs the app starts (that is how the config reaches
;; installs whose first-boot init.el predates it -- init.el is
;; user-owned after first boot).
;;
;; Inside the Emacshell app the whole directory is already on
;; EMACSLOADPATH, so all loads go by name.  Nothing here fetches
;; anything at load time (the fleet is installed on demand with
;; M-x khalidmacs-android-pkgs-install).
;;
;; Startup ordering: site-start.el loads BEFORE early-init.el,
;; package-activate-all, frame-initialize, tool-bar-setup, and init.el.
;; All GUI/frame/package configuration therefore defers to
;; `window-setup-hook' so it runs AFTER the Android GUI frame is live
;; and user init has completed.

;;; Code:

;; tests/check.sh drift-checks this against KHALIDMACS_VERSION in
;; .github/workflows/khalidmacs.yml: the dashboard header, the APK
;; versionName and the release train stay one number.
(defvar khalidmacs-version "0.1.7"
  "Khalidmacs Android release version.")

(defvar khalidmacs--setup-done nil
  "Non-nil once Khalidmacs window-setup configuration has run.")

(defvar khalidmacs--startup-error nil
  "First startup error string captured during Khalidmacs setup, if any.")

;; Prefix machinery (the app exports PREFIX; ~/usr is the defensive
;; fallback for stock org.gnu.emacs / Termux Emacs).
(defun khalidmacs-conc-prefix (&rest path-parts)
  "Return PATH-PARTS appended to the Termux prefix."
  (apply #'concat
         (or (getenv "PREFIX")
             (expand-file-name "usr" "~/"))
         path-parts))

(defun khalidmacs--load-step (file &optional noerror)
  "Load FILE cleanly and record the first failure in `khalidmacs--startup-error'."
  (condition-case err
      (load file noerror t)
    (error
     (let ((msg (format "%s: %s" file (error-message-string err))))
       (unless khalidmacs--startup-error
         (setq khalidmacs--startup-error msg))
       (message "khalidmacs startup error: %s" msg)))))

(defun khalidmacs--on-window-setup ()
  "Apply Khalidmacs configuration once the initial frame is ready."
  (unless khalidmacs--setup-done
    (setq khalidmacs--setup-done t)
    ;; khalid-common loads barebones relative to its own directory;
    ;; loading barebones first is safe and idempotent.
    (khalidmacs--load-step "barebones")
    (khalidmacs--load-step "khalid-common")
    (khalidmacs--load-step "khalidmacs-pkgs")
    (khalidmacs--load-step "khalid-shared")

    ;; The PERSONAL config ELs (Owner order, Discord 2026-12-05:
    ;; khalidmacs-android bundles the personal config): the same
    ;; files the desktop khalidmacs loads, bundled in the pack.
    ;; `use-package' is core since Emacs 29 -- the desktop's init.el
    ;; loads it before personal/, the pack's entry must do the same.
    ;; Order matters: keybindings defines the leader machinery
    ;; (khalid/set-leader-keys, which-key), the rest build on it;
    ;; org goes last.  Each failure is captured and non-fatal -- the
    ;; personal config must never block startup.
    (require 'use-package)
    (khalidmacs--load-step "khalid-keybindings")
    (khalidmacs--load-step "khalid-comm")
    (khalidmacs--load-step "khalid-llm")
    (khalidmacs--load-step "khalid-org")

    ;; Fish as the shell, when the bootstrap provides it (runs after
    ;; early-init.el and init.el's bash fallback).
    (condition-case err
        (let ((fish (khalidmacs-conc-prefix "/bin/fish")))
          (when (file-executable-p fish)
            (setq shell-file-name fish)
            (setenv "SHELL" fish)))
      (error
       (unless khalidmacs--startup-error
         (setq khalidmacs--startup-error
               (format "fish: %s" (error-message-string err))))))

    (when (display-graphic-p)
      (ignore-errors (redisplay t)))

    ;; The branded first screen (Owner order, Discord 2026-12-02:
    ;; no GNU Emacs logo on start): the base suppresses the splash
    ;; (inhibit-splash control) and opens *khalidmacs* via its
    ;; startup-buffer control; the dashboard fills it here.  A
    ;; dashboard failure is NOT a startup error -- Emacs stays fully
    ;; usable on *scratch*/*GNU Emacs*.
    (when (display-graphic-p)
      (condition-case err
          (progn
            (require 'khalidmacs-dashboard nil t)
            (when (fboundp 'khalidmacs-dashboard-render)
              (switch-to-buffer (khalidmacs-dashboard-render))))
        (error
         (message "khalidmacs: dashboard unavailable (%s)"
                  (error-message-string err)))))

    ;; Machine-readable readiness line read via android_run_debug_thread
    ;; in CI smoke tests and on-device bug reports.
    (terpri 'external-debugging-output)
    (princ
     (format "KHALIDMACS_STARTUP_OK frame=%s buffer=%s error=%s\n"
             (if (display-graphic-p) "gui" "tty")
             (if (window-live-p (selected-window))
                 (buffer-name (window-buffer (selected-window)))
               "none")
             (or khalidmacs--startup-error "none"))
     'external-debugging-output)))

(unless noninteractive
  (if after-init-time
      (khalidmacs--on-window-setup)
    (add-hook 'window-setup-hook #'khalidmacs--on-window-setup)))

(provide 'khalidmacs)

;;; khalidmacs.el ends here
