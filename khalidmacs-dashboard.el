;;; khalidmacs-dashboard.el --- the branded khalidmacs startup dashboard  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Khalid Rafi

;; Author: GLM 4.7 <glm-4.7@z.ai>
;;         Khalid Rafi <khaalidrafi@gmail.com>
;; Keywords: convenience, startup

;; SPDX-License-Identifier: GPL-3.0-or-later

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
;; Sections (Owner orders, Discord 2026-12-05):
;;   - Salah times for the configured location (org-awqat, bundled in
;;     the Android pack; offline solar astronomy, never the network),
;;     with the next prayer highlighted and its countdown.
;;   - Today's Hijri date, written IN ARABIC (Arabic month name +
;;     Arabic-Indic digits).
;;   - Today's agenda (scheduled + deadlines) AND the open agenda
;;     TODOs (undated TODOs show up too -- "agenda TODOs aren't
;;     showing up there" fixed).
;;   - Quick access buttons, recent files.
;;
;; Built-ins only besides org-awqat (org-agenda, calendar, recentf).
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
(declare-function org-get-heading "org" (&optional no-tags no-todo no-priority no-comment))
(declare-function org-entry-get "org" (pom property &optional inherit literal-nil))
(declare-function org-heading-components "org" ())
(declare-function org-clocking-p "org-clock" ())
(declare-function calendar-current-date "calendar" (&optional offset))
(declare-function calendar-islamic-from-absolute "cal-islam" (date))
(declare-function calendar-absolute-from-gregorian "calendar" (date))
(declare-function recentf-open-files "recentf" (&optional files))
(declare-function eshell "eshell" (&optional arg))
;; org-awqat is bundled in the Android pack (app/pins/org-awqat.txt);
;; on the desktop it is an ordinary package.  Absent = the prayer
;; section degrades to a friendly line.
(declare-function org-awqat-times "org-awqat" (&optional date))
(declare-function org-awqat-times-decimal "org-awqat" (&optional date))
(declare-function org-awqat-next-prayer "org-awqat" (&optional now))
(declare-function org-awqat-format-hijri-arabic "org-awqat" (hij))
(declare-function org-awqat-today-hijri "org-awqat" ())
(defconst org-awqat-prayer-labels
  '((fajr . "Fajr") (sunrise . "Sunrise") (dhuhr . "Dhuhr")
    (asr . "Asr") (maghrib . "Maghrib") (isha . "Isha"))
  "Mirror of org-awqat's own labels constant (same display names,
  kept local so this file loads without org-awqat).")
(defvar org-done-keywords)
(defvar org-agenda-custom-commands)
(defvar recentf-list)
(defvar org-directory)
(defvar org-mode-line-string)
(defvar khalidmacs-version)
(defvar org-awqat-latitude)
(defvar org-awqat-longitude)
(defvar org-awqat-method)

(defgroup khalidmacs-dashboard nil
  "The branded khalidmacs startup dashboard."
  :group 'khalidmacs)

(defconst khalidmacs-dashboard-buffer-name "*khalidmacs*"
  "Name of the dashboard buffer -- also the base's startup-buffer name.")

(defcustom khalidmacs-dashboard-latitude 23.8103
  "Dashboard Salah-times latitude, decimal degrees, north positive.
Defaults to Dhaka; the whole prayer section reads it (and the
longitude below) through org-awqat."
  :type 'number
  :group 'khalidmacs-dashboard)

(defcustom khalidmacs-dashboard-longitude 90.4125
  "Dashboard Salah-times longitude, decimal degrees, east positive.
Defaults to Dhaka."
  :type 'number
  :group 'khalidmacs-dashboard)

(defcustom khalidmacs-dashboard-prayer-method 'karachi
  "Dashboard Salah angle convention for Fajr and Isha.
Defaults to the University of Karachi convention (18/18), the one
Bangladesh's prayer timetables follow; MWL/ISNA/Egyptian and manual
angles are available through org-awqat."
  :type '(choice (const :tag "University of Karachi (18/18)" karachi)
                 (const :tag "Muslim World League (18/17)" mwl)
                 (const :tag "ISNA (15/15)" isna)
                 (const :tag "Egyptian General Authority (19.5/17.5)" egypt)
                 (const :tag "Umm al-Qura, Makkah" makkah))
  :group 'khalidmacs-dashboard)

(defconst khalidmacs-dashboard--banner
  '(
    " _  ___  _   _   _    ___ ___  __  __   _   ___ ___ "
    "| |/ / || | /_\\ | |  |_ _|   \\|  \\/  | /_\\ / __/ __|"
    "| ' <| __ |/ _ \\| |__ | || |) | |\\/| |/ _ \\ (__\\__ \\"
    "|_|\\_\\_||_/_/ \\_\\____|___|___/|_|  |_/_/ \\_\\___|___/"
    )
  "The khalidmacs banner.")

(defconst khalidmacs-dashboard--width 54
  "The dashboard's inner width (frame-friendly on a phone).")

(defun khalidmacs-dashboard--rule (char)
  "A full-width horizontal rule of CHARs."
  (make-string khalidmacs-dashboard--width char))

(defun khalidmacs-dashboard--hijri-arabic ()
  "Today's Hijri date written IN ARABIC, or nil.
org-awqat's Arabic formatter when available (the Android pack
bundles it); otherwise the built-in Islamic calendar with this
package's own Arabic month names and Arabic-Indic digits."
  (cond
   ((ignore-errors (require 'org-awqat nil t))
    (condition-case nil
        (org-awqat-format-hijri-arabic (org-awqat-today-hijri))
      (error nil)))
   ((ignore-errors (require 'cal-islam nil t))
    (condition-case nil
        (let* ((hij (calendar-islamic-from-absolute
                     (calendar-absolute-from-gregorian
                      (calendar-current-date))))
               (names ["محرم" "صفر" "ربيع الأول" "ربيع الآخر"
                       "جمادى الأولى" "جمادى الآخرة" "رجب" "شعبان"
                       "رمضان" "شوال" "ذو القعدة" "ذو الحجة"])
               (d (nth 1 hij)) (m (nth 0 hij)) (y (nth 2 hij)))
          (format "%s %s %s هـ" d (aref names (1- m)) y))
      (error nil)))))

(defun khalidmacs-dashboard--prayer-lines ()
  "Today's Salah times as dashboard lines, or a friendly fallback.
The next prayer is highlighted with its countdown.  All times come
from the bundled org-awqat (offline solar astronomy)."
  (condition-case err
      (if (not (ignore-errors (require 'org-awqat nil t)))
          (list "  Salah times: the org-awqat package is missing here"
                "  (the Android pack bundles it; M-x khalidmacs-android-pkgs-install)")
        (let* ((org-awqat-latitude khalidmacs-dashboard-latitude)
               (org-awqat-longitude khalidmacs-dashboard-longitude)
               (org-awqat-method khalidmacs-dashboard-prayer-method)
               (times (org-awqat-times))
               (next (car (org-awqat-next-prayer)))
               (now (decode-time))
               (now-h (+ (nth 2 now) (/ (nth 1 now) 60.0)))
               lines)
          (dolist (cell times)
            (let* ((prayer (car cell))
                   (tstr (cdr cell))
                   (dec (cdr (assoc prayer (org-awqat-times-decimal))))
                   (next-p (eq prayer next))
                   (left (and next-p dec (- dec now-h)))
                   (label (format "  %-8s %-6s"
                                  (cdr (assoc prayer org-awqat-prayer-labels))
                                  tstr))
                   (line (concat
                          (propertize
                           (if next-p " ◆ " "   ")
                           'font-lock-face
                           (if next-p 'font-lock-warning-face
                             'font-lock-comment-face))
                          (propertize label
                                      'font-lock-face
                                      (if next-p 'font-lock-keyword-face
                                        'default))
                          (cond
                           ((not next-p) "")
                           ((and left (>= left 0))
                            (propertize
                             (format "in %dh %02dm"
                                     (floor left) (floor (mod (* left 60) 60)))
                             'font-lock-face 'font-lock-comment-face))
                           (t "")))))
              (push line lines)))
          (nreverse lines)))
    (error (list (format "  Salah times unavailable: %s"
                         (error-message-string err))))))

(defun khalidmacs-dashboard--format-entry (entry)
  "Format one agenda ENTRY (a propertized string) as a dashboard line."
  (let* ((cat (get-text-property 0 'org-category entry))
         (extra (or (get-text-property 0 'extra entry) ""))
         (time (or (get-text-property 0 'time entry) ""))
         (head (substring-no-properties entry)))
    (string-join
     (delq nil
           (list (format "%-12s" (concat (or cat "org") ":"))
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

(defun khalidmacs-dashboard--todo-lines ()
  "The open agenda TODOs as dashboard lines (top 8, newest context first).
Undated TODOs included -- the agenda's own day view only shows
dated entries, the dashboard shows BOTH."
  (condition-case nil
      (progn
        (require 'org)
        (let ((rows nil))
          (org-map-entries
           (lambda ()
             (let ((state (org-get-todo-state))
                   (head (org-get-heading t t t t)))
               (when (and state (not (member state org-done-keywords)))
                 (push (cons state head) rows))))
           "-TODO=\"\"|-DONE" 'agenda)
          (if (null rows)
              nil
            (let ((n 0) lines)
              (dolist (row (nreverse rows))
                (when (< n 8)
                  (setq n (1+ n))
                  (push (concat
                         "  "
                         (propertize (format "%-5s" (car row))
                                     'font-lock-face
                                     'font-lock-warning-face)
                         (propertize (cdr row)
                                     'font-lock-face 'default))
                        lines)))
              (nreverse lines)))))
    (error nil)))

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
           "-TODO=\"\"|-DONE" 'agenda)
          n))
    (error nil)))

(defun khalidmacs-dashboard--clock-line ()
  "Return a description of the running org clock, or nil."
  (condition-case nil
      (when (and (org-clocking-p)
                 (stringp org-mode-line-string))
        (format "Clocking: %s" org-mode-line-string))
    (error nil)))

(defun khalidmacs-dashboard--insert-section (title &optional face)
  "Insert the section TITLE with its separator."
  (insert "\n")
  (insert (propertize (format "── %s " (upcase title))
                      'font-lock-face (or face 'font-lock-keyword-face)))
  (insert (propertize (make-string
                       (max 2 (- khalidmacs-dashboard--width
                                 (length title) 4))
                       ?─)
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
  (insert "  ")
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
        (hijri (khalidmacs-dashboard--hijri-arabic))
        (todos (khalidmacs-dashboard--todo-count))
        (clock (khalidmacs-dashboard--clock-line))
        (agenda (khalidmacs-dashboard--agenda-lines))
        (todo-lines (khalidmacs-dashboard--todo-lines))
        (prayers (khalidmacs-dashboard--prayer-lines)))
    (with-current-buffer buf
      (erase-buffer)
      ;; Banner + identity line.
      (dolist (line khalidmacs-dashboard--banner)
        (insert "  " (propertize line 'font-lock-face 'bold) "\n"))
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
        (insert (propertize (concat "  " meta)
                            'font-lock-face 'font-lock-comment-face)))
      (insert "\n")
      ;; Salah times (Owner order, Discord 2026-12-05).
      (khalidmacs-dashboard--insert-section "Salah times")
      (dolist (line prayers)
        (insert line "\n"))
      ;; The agenda (Owner order 2026-12-02: a must).
      (khalidmacs-dashboard--insert-section "Today")
      (if (and (listp agenda) (null agenda))
          (insert "  Nothing scheduled today.\n")
        (dolist (line agenda)
          (insert "  " line "\n")))
      ;; Open TODOs (Owner order, Discord 2026-12-05: agenda TODOs
      ;; must show up here too, undated ones included).
      (when todo-lines
        (khalidmacs-dashboard--insert-section "Todo")
        (dolist (line todo-lines)
          (insert line "\n")))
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
               (format "  %s · g refresh · a today · w week · t todos"
                       (if (featurep 'android) "khalidmacs on Android"
                         "khalidmacs"))
               'font-lock-face 'font-lock-comment-face))
      (insert "\n")
      (goto-char (point-min))
      (special-mode)
      ;; Buffer-local keymap tweaks on top of special-mode.
      (use-local-map (copy-keymap (current-local-map)))
      (define-key (current-local-map) (kbd "g") #'khalidmacs-dashboard-refresh)
      (define-key (current-local-map) (kbd "a") (lambda () (interactive)
                               (khalidmacs-dashboard--today-agenda)))
      (define-key (current-local-map) (kbd "w") (lambda () (interactive) (org-agenda-list nil nil 7)))
      (define-key (current-local-map) (kbd "t") (lambda () (interactive) (org-todo-list)))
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
