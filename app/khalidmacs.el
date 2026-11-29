;;; khalidmacs.el --- the bundled .emacs.d entry (Khalidmacs app)  -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later

;; Installed by the khalidmacs-android build (app/apply.sh) as the
;; `khalidmacs' site-lisp package: the config files from this repo
;; (barebones.el, khalid-common.el, khalidmacs-pkgs.el,
;; khalid-shared.el) live in the SAME directory, and Emacshell's
;; site-start requires THIS file for every interactive Emacs the app
;; starts (that is how the config reaches installs whose first-boot
;; init.el predates it -- init.el is user-owned after first boot).
;;
;; Inside the Emacshell app the whole directory is already on
;; EMACSLOADPATH, so all loads go by name.  Nothing here fetches
;; anything at load time (the fleet is installed on demand with
;; M-x khalidmacs-android-pkgs-install).

;;; Code:

;; Prefix machinery (the app exports PREFIX; ~/usr is the defensive
;; fallback for stock org.gnu.emacs / Termux Emacs).
(defun khalidmacs-conc-prefix (&rest path-parts)
  "Return PATH-PARTS appended to the Termux prefix."
  (apply #'concat
         (or (getenv "PREFIX")
             (expand-file-name "usr" "~/"))
         path-parts))

;; barebones + common + the fleet.  khalid-common's absolute
;; ~/emacs-android load was rewritten to a by-name load by apply.sh.
(load "barebones" nil t)
(load "khalid-common" nil t)
(load "khalidmacs-pkgs" t)

;; Fish as the shell, when the bootstrap has it (khalidmacs-android
;; preference; bash otherwise -- the app's early-init sets that).
(unless noninteractive
  (let ((fish (khalidmacs-conc-prefix "/bin/fish")))
    (when (file-executable-p fish)
      (setq shell-file-name fish)
      (setenv "SHELL" fish))))

(provide 'khalidmacs)

;;; khalidmacs.el ends here
