;;; khalid-shared.el --- shared bits between the flavors  -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later

;; mu4e lives in the Termux prefix ($PREFIX/share/emacs/site-lisp/),
;; present only after `pkg install mu'; wire it when it is there and
;; stay silent on a fresh boot (the pack is bundled before any fleet
;; install -- same fresh-boot guard law as the personal files).

(defvar mu4e-installation-path
  (substitute-in-file-name "$PREFIX/share/emacs/site-lisp/mu4e/"))

(when (file-directory-p mu4e-installation-path)
  (add-to-list 'load-path mu4e-installation-path)
  (use-package mu4e
    :commands (mu4e)))

;;; khalid-shared.el ends here
