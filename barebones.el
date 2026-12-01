;;; barebones.el --- Minimal Android Emacs defaults -*- lexical-binding: t; -*-

;;; Commentary:
;; Core interactive defaults shared by standalone ~/emacs-android and
;; the bundled Khalidmacs site-lisp package.

;;; Code:

(declare-function find-font "font.c" (spec &optional frame))
(declare-function font-spec "font.c" (&rest args))
(declare-function set-frame-font "frame" (font &optional keep-size frames inhibit-customize))
(declare-function modifier-bar-mode "android-win" (&optional arg))
(declare-function global-visual-wrap-prefix-mode "visual-wrap" (&optional arg))
(declare-function server-running-p "server" (&optional name))

(defvar server-process)
(defvar tool-bar-position)
(defvar overriding-text-conversion-style)
(defvar touch-screen-display-keyboard)

(defvar khalidmacs--barebones-loaded nil
  "Non-nil once `barebones.el' settings have been applied.")

(defun khalidmacs--apply-default-font (&optional frame)
  "Apply JetBrains Mono on graphic FRAME when that font is installed."
  (let ((target (or frame (selected-frame))))
    (when (and (display-graphic-p target)
               (fboundp 'find-font)
               (fboundp 'font-spec)
               (fboundp 'set-frame-font)
               (find-font (font-spec :family "JetBrains Mono") target))
      (with-selected-frame target
        (set-frame-font "JetBrains Mono" nil t)))))

(defun khalidmacs--ensure-server ()
  "Start the Emacs server cleanly when not already running."
  (when (and (not (bound-and-true-p server-process))
             (or (not (fboundp 'server-running-p))
                 (not (server-running-p))))
    (condition-case err
        (server-start)
      (error
       (message "khalidmacs: server-start skipped (%s)"
                (error-message-string err))))))

(unless khalidmacs--barebones-loaded
  (setq khalidmacs--barebones-loaded t)

  ;; Start the server at launch to support opening files.
  (unless noninteractive
    (khalidmacs--ensure-server))

  ;; Set default font when a graphic frame is ready and the font exists.
  (khalidmacs--apply-default-font)
  (add-hook 'after-make-frame-functions #'khalidmacs--apply-default-font)

  ;; Use text mode by default for undefined file modes instead of fundamental mode.
  (setq-default major-mode 'text-mode)
  ;; Preserve normal keybinding dispatch alongside Android IMEs (e.g. Evil).
  (setq overriding-text-conversion-style nil)

  ;; Customize options initialized with special setters safely across Emacs versions.
  (when (boundp 'tool-bar-position)
    (customize-set-variable 'tool-bar-position 'bottom))

  ;; Enable modifier bar for using modifier keys without a hardware keyboard.
  (when (fboundp 'modifier-bar-mode)
    (modifier-bar-mode 1))

  ;; Enable visual-line-mode globally and indent wrapped lines where supported.
  (global-visual-line-mode 1)
  (when (fboundp 'global-visual-wrap-prefix-mode)
    (global-visual-wrap-prefix-mode 1))

  ;; Keep recent files list in interactive sessions.
  (unless noninteractive
    (when (fboundp 'recentf-mode)
      (recentf-mode 1)))

  ;; Always display on-screen keyboard on touch devices.
  (setq touch-screen-display-keyboard t))

;;; barebones.el ends here
