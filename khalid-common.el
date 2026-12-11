;;; khalid-common.el --- Common Android Emacs setup -*- lexical-binding: t; -*-

;;; Code:

(declare-function find-font "font.c" (spec &optional frame))
(declare-function font-spec "font.c" (&rest args))
(declare-function set-fontset-font "fontset.c" (name target font-spec &optional frame add))
(declare-function tool-bar-mode "tool-bar" (&optional arg))
(declare-function tool-bar-add-item "tool-bar" (icon def key &rest props))
(declare-function org-link-set-parameters "ol" (type &rest parameters))
(declare-function org-entry-get "org" (pom property &optional inherit literal-nil))
(declare-function org-entry-properties "org" (&optional pom which))

(defvar use-default-font-for-symbols)
(defvar touch-screen-preview-select)
(defvar tool-bar-map)
(defvar Info-directory-list)
(defvar browse-url-elinks-wrapper)
(defvar telega-use-images)
(defvar telega-emoji-use-images)
(defvar telega-server-libs-prefix)

;; barebones.el sits NEXT TO this file, wherever it is installed:
;; ~/emacs-android standalone, or the app's site-lisp package dir
;; (the Khalidmacs APK installs this file into
;; ~/.emacs.d/site-lisp/khalidmacs/ on EMACSLOADPATH -- an absolute
;; ~/emacs-android path would only work standalone).
(let ((dir (file-name-directory (or load-file-name buffer-file-name))))
  (when dir
    (load (expand-file-name "barebones.el" dir) nil t)))

(when (fboundp 'tool-bar-mode)
  (tool-bar-mode 1))

(defun khalidmacs--setup-fontsets (&optional frame)
  "Configure fallback fontsets on graphic FRAME for available fonts."
  (let ((target (or frame (selected-frame))))
    (when (and (display-graphic-p target)
               (fboundp 'find-font)
               (fboundp 'font-spec)
               (fboundp 'set-fontset-font))
      (when (find-font (font-spec :family "Symbols Nerd Font Mono") target)
        (set-fontset-font t 'unicode "Symbols Nerd Font Mono" nil 'prepend))
      ;; Arabic: the Noto Sans cut, prepended for the whole default
      ;; fontset (Android shapes Arabic through it).
      (when (find-font (font-spec :family "Noto Sans Arabic") target)
        (set-fontset-font "fontset-default" nil "Noto Sans Arabic" nil 'prepend))
      ;; Bangla: NOTO BENGALI (Owner order, Discord 2026-12-11: "set
      ;; its Bangla font to Noto Bengali"), falling back to Noto Sans
      ;; Bengali only when the serif cut is not installed (stock
      ;; Android ships the Sans family system-wide).
      (let ((bangla (seq-find (lambda (f)
                                (find-font (font-spec :family f) target))
                              '("Noto Bengali" "Noto Sans Bengali"))))
        (when bangla
          (set-fontset-font "fontset-default" nil bangla nil 'prepend)))
      (setq use-default-font-for-symbols nil)
      (when (find-font (font-spec :family "Symbola") target)
        (set-fontset-font t 'symbol "Symbola" nil 'prepend))
      (when (find-font (font-spec :family "Noto Color Emoji") target)
        (set-fontset-font t 'emoji "Noto Color Emoji" nil 'prepend))
      (message "Fontsets successfully set!"))))

(khalidmacs--setup-fontsets)
(add-hook 'after-make-frame-functions #'khalidmacs--setup-fontsets)

(setq touch-screen-preview-select t)

;; Add tab key to tool bar.
(defun my-insert-tab-key ()
  "Insert TAB key, like pressing TAB in keyboard would."
  (interactive)
  (push ?\t unread-command-events))

(defun khalidmacs--setup-toolbar ()
  "Add the convenience TAB button to `tool-bar-map' once."
  (when (and (display-graphic-p)
             (fboundp 'tool-bar-add-item)
             (boundp 'tool-bar-map)
             (keymapp tool-bar-map)
             (not (lookup-key tool-bar-map [my-tab-btn])))
    (condition-case err
        (tool-bar-add-item "right-arrow" #'my-insert-tab-key 'my-tab-btn)
      (error
       (message "khalidmacs: toolbar setup skipped (%s)"
                (error-message-string err))))))

(if after-init-time
    (khalidmacs--setup-toolbar)
  (add-hook 'window-setup-hook #'khalidmacs--setup-toolbar))

(defun conc-env (var &rest path-parts)
  "Concatenate environment variable VAR with PATH-PARTS, or nil if unset."
  (let ((base (getenv var)))
    (when base
      (apply #'concat base path-parts))))

(let ((askpass (conc-env "HOME" "/.git-askpass")))
  (when askpass
    (setenv "GIT_ASKPASS" askpass)))

;; Return the value of Termux prefix from $PREFIX.
(defun get-prefix ()
  "Return the Termux prefix directory from $PREFIX."
  (getenv "PREFIX"))

(when (and (featurep 'android) (boundp 'Info-directory-list))
  (add-to-list 'Info-directory-list (expand-file-name "~/info")))

;; EDITOR: the emacsclient of THIS Emacs installation -- never a
;; hard-coded org.gnu.emacs path.  The Android port ships emacsclient
;; as <package>/lib/<arch>/libemacsclient.so (on PATH via native lib
;; dir or next to invocation-directory); Termux Emacs has `emacsclient'
;; on exec-path.
(let* ((home (getenv "HOME"))
       (client
        (cond
         ((executable-find "libemacsclient.so"))
         ((and invocation-directory
               (file-exists-p
                (expand-file-name "libemacsclient.so" invocation-directory)))
          (expand-file-name "libemacsclient.so" invocation-directory))
         ((and (featurep 'android) home
               (file-exists-p
                (expand-file-name "../lib/libemacsclient.so" home)))
          (expand-file-name "../lib/libemacsclient.so" home))
         ((executable-find "emacsclient")))))
  (when client
    (setenv "EDITOR" (concat client " -c"))))

;; Telega settings only -- never fetch via `:vc' at load/startup time
;; (AGENTS.md: fleet packages are installed explicitly via
;; `khalidmacs-android-pkgs-install').
(setq telega-use-images nil
      telega-emoji-use-images nil)
(with-eval-after-load 'telega
  (setq telega-server-libs-prefix (get-prefix)))

(let ((local-bin (expand-file-name "~/.local/bin/"))
      (cur-path (getenv "PATH")))
  (unless (and cur-path (member local-bin (parse-colon-path cur-path)))
    (setenv "PATH"
            (if (and cur-path (not (string= "" cur-path)))
                (concat local-bin ":" cur-path)
              local-bin)))
  (add-to-list 'exec-path local-bin))

(defun khalid/start-rdircd ()
  "Start rdircd inside the Arch proot-distro container."
  (start-process-shell-command
   "rdircd" "*rdircd log*"
   "proot-distro login --termux-home archlinux -- rdircd"))

(setq browse-url-elinks-wrapper nil)

(with-eval-after-load 'org
  (org-link-set-parameters
   "tel"
   :follow (lambda (number)
             (start-process-shell-command
              "termux-dial"
              nil
              (concat "am start -a android.intent.action.DIAL -d tel:"
                      (replace-regexp-in-string "[^+0-9*#]" "" number))))))

(defun org-contacts-dial-phone-at-point ()
  "Dial phone at point (:TEL: or :item1.TEL:) via Android dialer."
  (interactive)
  (let* ((number (or (org-entry-get (point) "TEL")
                     (org-entry-get (point) "TEL;TYPE=\"voice,work\"")
                     (org-entry-get (point) "item1.TEL"))))
    (if number
        (start-process-shell-command
         "termux-dial"
         nil
         (concat "am start -a android.intent.action.DIAL -d tel:"
                 (replace-regexp-in-string "[^+0-9*#]" "" number)))
      (message "No usable phone number property found at point!"))))

(defun org-contacts-dial-any-phone-at-point ()
  "Interactively dial any phone number on the current org-contacts entry."
  (interactive)
  (let* ((all-props (org-entry-properties (point)))
         (tel-props
          (seq-filter
           (lambda (prop)
             (or (string-match-p "\\`TEL" (car prop))
                 (string-match-p "\\`item[0-9]+\\.TEL\\'" (car prop))))
           all-props))
         (choices
          (mapcar (lambda (prop)
                    (cons (format "%s: %s" (car prop) (cdr prop)) (cdr prop)))
                  tel-props)))
    (cond
     ((null choices)
      (message "No phone number found in properties at point!"))
     ((= 1 (length choices))
      (org-contacts--dial-number (cdar choices)))
     (t
      (let ((choice (completing-read "Choose number: " (mapcar #'car choices) nil t)))
        (org-contacts--dial-number (cdr (assoc choice choices))))))))

(defun org-contacts--dial-number (number)
  "Dial NUMBER using Android's dialer.  Cleans for tel: URI."
  (let* ((cleaned (replace-regexp-in-string "[^+0-9*#]" "" number)))
    (start-process-shell-command
     "termux-dial" nil
     (concat "am start -a android.intent.action.DIAL -d tel:" cleaned))))

;;; khalid-common.el ends here
