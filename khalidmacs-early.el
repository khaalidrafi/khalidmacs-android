;;; khalidmacs-early.el --- the khalidmacs branding pass, pure EL  -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later

;; The branding pass of the Khalidmacs build (Owner order, Discord
;; 2026-12-03: "you don't need to modify Android code to change
;; startup buffer.  It can be changed through EL.  Emacshell won't
;; contain anything related [to downstream] personalization, except
;; those branding patches will be generalized for usage by
;; everyone.").
;;
;; The Emacshell base's site-start loads this file (the pack early-EL
;; phase, emacshell 733ab84+) BEFORE user init and before the first
;; frame -- the only phase where the variables below still take
;; effect.  The base stays 100% generic: it knows nothing about
;; Khalidmacs; this file is the whole branding pass -- no -Papp
;; property, no Android code, plain EL only.

;;; Code:

(defvar fancy-splash-image)

;; No GNU splash: the khalidmacs dashboard owns the first screen (the
;; pack's entry file, khalidmacs.el, fills *khalidmacs* at
;; window-setup).
(setq inhibit-startup-screen t
      inhibit-splash-screen t)

;; Brand the in-Emacs splash logo image too (if the user re-enables
;; the splash or runs `about-emacs'), keeping GNU's image out.
(let ((dir (file-name-directory (or load-file-name buffer-file-name))))
  (when dir
    (let ((logo (expand-file-name "khalidmacs-logo.png" dir)))
      (when (file-readable-p logo)
        (setq fancy-splash-image logo)))))

;; The first frame opens the khalidmacs dashboard buffer, not
;; *scratch*.  A FUNCTION, never a plain string: a string would be
;; visited as a FILE when no buffer with that name exists yet
;; (proven on the emulator by the v0.1.5 train, run 46897500944).
(setq initial-buffer-choice
      (lambda () (get-buffer-create "*khalidmacs*")))

(provide 'khalidmacs-early)

;;; khalidmacs-early.el ends here
