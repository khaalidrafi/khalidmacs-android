;;; khalidmacs-dashboard.el --- the branded khalidmacs startup dashboard  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Khalid Rafi

;; Author: GLM 4.7 <glm-4.7@z.ai>
;;         Khalid Rafi <khaalidrafi@gmail.com>
;; Keywords: convenience, startup

;;; Commentary:

;; The khalidmacs branded first screen (Owner order, Discord
;; 2026-12-02: no GNU Emacs splash -- "complete the branding"), shared
;; between the two khalidmacs repos:
;;
;;   - khalidmacs-android ships it in the `khalidmacs' pack, displayed
;;     by the pack entry at window-setup time (first boot included);
;;     the base suppresses the GNU splash via the inhibit-splash
;;     control so the dashboard IS the first screen.
;;   - the desktop khalidmacs uses `khalidmacs-dashboard-get' as
;;     `initial-buffer-choice' (replacing the plain agenda view -- the
;;     agenda is now a SECTION of the dashboard, per "showing agenda in
;;     dashboard is a must").
;;
;; Built-ins only: org-agenda, calendar and recentf (when enabled).
;; Nothing is fetched, nothing external is required, every section
;; degrades to a friendly line instead of erroring, and the whole
;; render is error-captured so a dashboard bug can never block
;; startup.

;;; Code:

(require 'button)
(require 'subr-x)

(declare-function org-agenda-list "org-agenda" (&optional arg start-day span with-hour))
(declare-function org-agenda "org-agenda" (&optional arg keys restriction))
(declare-function org-agenda-get-day-entries "org-agenda" (file date &optional with-hour))
(declare-function org-agenda-files "org-agenda" (&optional unrestricted))
(declare-function org-todo-list "org-agenda" (&optional arg))
(declare-function org-capture "org-capture" (&optional goto keys))
(declare-function org-map-entries "org" (func &optional match scope &rest skip))
(declare-function org-get-todo-state "org" ())
(defvar org-done-keywords)
(declare-function org-clocking-p "org-clock" ())
(declare-function calendar-current-date "calendar" (&optional offset))
(declare-function calendar-islamic-date-string "cal-islam" (&optional date))
(declare-function recentf-open-files "recentf" (&optional files))
(declare-function eshell "eshell" (&optional arg))
(defvar recentf-list)
(defvar org-directory)
(defvar org-mode-line-string)
(defvar khalidmacs-version)

(defvar org-agenda-custom-commands)

(defgroup khalidmacs-dashboard nil
  "The branded khalidmacs startup dashboard."
  :group 'khalidmacs)

(defconst khalidmacs-dashboard-buffer-name "*khalidmacs*"
  "Name of the dashboard buffer -- also the base's startup-buffer name.")

(defvar khalidmacs-dashboard--banner
  '(
    " _  ___  _   _   _    ___ ___  __  __   _   ___ ___ "
    "| |/ / || | /_\\ | |  |_ _|   \\|  \\/  | /_\\ / __/ __|"
    "| ' <| __ |/ _ \\| |__ | || |) | |\\/| |/ _ \\ (__\\__ \\"
    "|_|\\_\\_||_/_/ \\_\\____|___|___/|_|  |_/_/ \\_\\___|___/"
    "                                                    "
    )
  "The khalidmacs banner.")

(defun khalidmacs-dashboard--hijri ()
  "Return today's Hijri date string, or nil.
Uses khalid-hijri's Arabic date when loaded (desktop), else the
built-in Islamic calendar."
  (ignore-errors (require 'cal-islam))
  (cond ((fboundp 'calendar-hijri-date-string)
         (condition-case nil (calendar-hijri-date-string) (error nil)))
        ((fboundp 'calendar-islamic-date-string)
         (condition-case nil (calendar-islamic-date-string) (error nil)))))

(defun khalidmacs-dashboard--format-entry (entry)
  "Format one agenda ENTRY (a propertized string) as a dashboard line."
  (let* ((cat (get-text-property 0 'org-category entry))
         (extra (or (get-text-property 0 'extra entry) ""))
         (time (or (get-text-property 0 'time entry) ""))
         (head (substring-no-properties entry)))
    (string-join
     (delq nil
           (list (format "%-14s" (concat (or cat "org") ":"))
                 (unless (string-empty-p extra) extra)
                 (unless (string-empty-p time) time)
                 head))
     " ")))

(defun khalidmacs-dashboard--agenda-lines ()
  "Return today's agenda entry lines as a list of strings.
Uses `org-agenda-get-day-entries' directly -- no agenda buffer or
window is touched, so the dashboard never disturbs an agenda the
user has open."
  (condition-case err
      (progn
        (require 'org-agenda)
        (let ((files (org-agenda-files))
              (date (calendar-current-date))
              (skip-done (and (boundp 'org-done-keywords)
                              org-done-keywords))
              entries)
          (if (null files)
              (list "No agenda files yet -- add files to `org-agenda-files'.")
            (dolist (file files)
              (dolist (entry (org-agenda-get-day-entries file date))
                (let ((state (get-text-property 0 'todo-state entry)))
                  (unless (and state skip-done
                               (member state skip-done))
                    (push (khalidmacs-dashboard--format-entry entry)
                          entries)))))
            (nreverse entries))))
    (error (list (format "Agenda unavailable: %s"
                         (error-message-string err))))))

(defun khalidmacs-dashboard--todo-count ()
  "Count open TODO entries across `org-agenda-files', or nil."
  (condition-case nil
      (progn
        (require 'org)
        (let ((n 0))
          (org-map-entries
           (lambda ()
             (unless (member (org-get-todo-state) org-done-keywords)
               (setq n (1+ n))))
           nil 'agenda)
          n))
    (error nil)))

(defun khalidmacs-dashboard--clock-line ()
  "Return a description of the running org clock, or nil."
  (condition-case nil
      (when (and (org-clocking-p)
                 (stringp org-mode-line-string))
        (format "Clocking: %s" org-mode-line-string))
    (error nil)))

(defun khalidmacs-dashboard--insert-section (title)
  "Insert the section TITLE with its separator."
  (insert "\n")
  (insert (propertize (upcase title) 'font-lock-face 'font-lock-keyword-face))
  (insert "\n")
  (insert (propertize (make-string (min 60 (max 8 (length title))) ?-)
                      'font-lock-face 'font-lock-comment-face))
  (insert "\n"))

(defun khalidmacs-dashboard--insert-button (label action)
  "Insert a button labelled LABEL running the function ACTION."
  (insert-text-button label
                      'action (lambda (&rest _) (funcall action))
                      'follow-link t
                      'help-echo (format "khalidmacs: %s" label))
  (insert "  "))

(defun khalidmacs-dashboard--today-agenda ()
  "Open the daily agenda: the custom \"d\" command when one is
configured (the desktop khalidmacs defines \"Today's Agenda\"),
else the built-in day view."
  (if (and (boundp 'org-agenda-custom-commands)
           (assoc "d" org-agenda-custom-commands))
      (org-agenda nil "d")
    (org-agenda-list)))

(defun khalidmacs-dashboard--insert-quick-access ()
  "Insert the quick access button row."
  (khalidmacs-dashboard--insert-button
   "Today" #'khalidmacs-dashboard--today-agenda)
  (khalidmacs-dashboard--insert-button
   "Week" (lambda () (org-agenda-list nil nil 7)))
  (khalidmacs-dashboard--insert-button
   "TODOs" (lambda () (org-todo-list)))
  (khalidmacs-dashboard--insert-button
   "Capture" (lambda () (org-capture)))
  (when (and (boundp 'org-directory) (stringp org-directory)
             (file-directory-p org-directory))
    (khalidmacs-dashboard--insert-button
     "Org files" (lambda () (dired org-directory))))
  (when (and (fboundp 'recentf-open-files)
             (boundp 'recentf-list) recentf-list)
    (khalidmacs-dashboard--insert-button
     "Recent files" #'recentf-open-files))
  (khalidmacs-dashboard--insert-button
   "Terminal" (lambda () (eshell))))

(defun khalidmacs-dashboard--insert-recent ()
  "Insert up to five recent files as find-file buttons; return non-nil if any."
  (when (and (boundp 'recentf-list) recentf-list)
    (khalidmacs-dashboard--insert-section "Recently opened")
    (let ((n 0))
      (dolist (file recentf-list)
        (when (< n 5)
          (setq n (1+ n))
          (insert "  ")
          (insert-text-button (abbreviate-file-name file)
                              'action (lambda (&rest _) (find-file file))
                              'follow-link t
                              'help-echo file)
          (insert "\n"))))
    t))

(defun khalidmacs-dashboard-render ()
  "Render the dashboard into a fresh `*khalidmacs*' buffer; return it."
  (let ((buf (get-buffer-create khalidmacs-dashboard-buffer-name))
        (inhibit-read-only t)
        (hijri (khalidmacs-dashboard--hijri))
        (todos (khalidmacs-dashboard--todo-count))
        (clock (khalidmacs-dashboard--clock-line))
        (agenda (khalidmacs-dashboard--agenda-lines)))
    (with-current-buffer buf
      (erase-buffer)
      ;; Banner + identity line.
      (dolist (line khalidmacs-dashboard--banner)
        (insert (propertize line 'font-lock-face 'bold))
        (insert "\n"))
      (insert (propertize "  Khalid's Macros  --  Emacs = Editor Macros"
                          'font-lock-face 'font-lock-comment-face))
      (insert "\n")
      (let ((meta (mapconcat #'identity
                             (delq nil
                                   (list (format-time-string "%A %-d %B %Y")
                                         hijri
                                         (when todos
                                           (format "%d open TODOs" todos))
                                         (when (boundp 'khalidmacs-version)
                                           (format "v%s" khalidmacs-version))))
                             "  ·  ")))
        (insert (propertize meta 'font-lock-face 'font-lock-comment-face)))
      (insert "\n")
      ;; The agenda (Owner order 2026-12-02: a must).
      (khalidmacs-dashboard--insert-section "Today")
      (if (and (listp agenda) (null agenda))
          (insert "  Nothing scheduled today.\n")
        (dolist (line agenda)
          (insert "  " line "\n")))
      ;; The running clock, when any.
      (when clock
        (insert "\n  "
                (propertize clock 'font-lock-face 'font-lock-warning-face)
                "\n"))
      ;; Quick access.
      (insert "\n")
      (khalidmacs-dashboard--insert-quick-access)
      (insert "\n")
      ;; Recent files.
      (khalidmacs-dashboard--insert-recent)
      ;; Footer.
      (insert (propertize
               (format "  %s · g refresh · a today · w week · q quit"
                       (if (featurep 'android) "khalidmacs on Android"
                         "khalidmacs"))
               'font-lock-face 'font-lock-comment-face))
      (insert "\n")
      (goto-char (point-min))
      (special-mode)
      ;; Buffer-local keymap tweaks on top of special-mode.
      (use-local-map (copy-keymap (current-local-map)))
      (define-key (current-local-map) (kbd "g") #'khalidmacs-dashboard-refresh)
      (define-key (current-local-map)
                  (kbd "a") (lambda () (interactive)
                               (khalidmacs-dashboard--today-agenda)))
      (define-key (current-local-map)
                  (kbd "w") (lambda () (interactive) (org-agenda-list nil nil 7)))
      (setq buffer-read-only t))
    buf))

(defun khalidmacs-dashboard-refresh ()
  "Re-render the dashboard buffer and keep point in it."
  (interactive)
  (khalidmacs-dashboard-render))

(defun khalidmacs-dashboard-get ()
  "Return the rendered dashboard buffer (for `initial-buffer-choice')."
  (condition-case err
      (khalidmacs-dashboard-render)
    (error
     (message "khalidmacs: dashboard unavailable (%s)"
              (error-message-string err))
     nil)))

(defun khalidmacs-dashboard-show ()
  "Display the khalidmacs dashboard."
  (interactive)
  (let ((buf (khalidmacs-dashboard-get)))
    (when buf
      (if (and (display-graphic-p) (not noninteractive))
          (switch-to-buffer buf)
        (display-buffer buf)))))

(provide 'khalidmacs-dashboard)

;;; khalidmacs-dashboard.el ends here
