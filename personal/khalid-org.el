;;; khalid-org.el --- Org for Android  -*- lexical-binding: t -*-

;; -*- mode: emacs-lisp; lexical-binding: t -*-

;; Trimmed port of the PC personal/khalid-org.el with the GTD layer taken
;; out: no capture templates, no custom agenda commands, no ~/org/gtd/
;; agenda-file list.  What remains is plain Org behaviour, the org-docs
;; reader, and the Android-only bits (tel: dialing, org-contacts helpers).
;; New on the phone (not on the PC): actlog, the StayFree-style activity
;; tracker that journals Emacs time as Org clock data.
;; Also still dropped as before (heavy or PC-only): org-roam,
;; org-pomodoro, org-alert/habit-stats, activitywatch views, the "c"
;; contacts capture template, org-appear.

;;; Code:

;; ====================
;; KEYBINDINGS
;; ====================

(defvar org-agenda-files)
(defvar org-docs-dir)
(defvar recentf-exclude)
;; Defined in the bundled khalid-keybindings.el (loads first).
(declare-function khalid/set-leader-keys nil (key def &rest bindings))
(declare-function khalid/declare-prefix nil (prefix name &rest more))
(declare-function org-capture "org-capture" (&optional goto keys))
(declare-function org-todo-list "org-agenda" (&optional arg))
(declare-function org-activity-mode "org-activity" (&optional arg))
(declare-function org-docs-recentf-mode "org-docs" (&optional arg))
(declare-function org-habit-extended-start-reminders "org-habit-extended" ())
(declare-function org-habit-extended "org-habit-extended" ())

(defun khalid/org-agenda-find-file ()
  "Find one of the `org-agenda-files'."
  (interactive)
  (find-file (completing-read "Find Org agenda file: " org-agenda-files nil t)))

(defun khalid/org-keys ()
  "Org leader keys kept from the PC: clocking, agenda, headings.
The GTD entry points (oF/oG capture+gtd files, oC/oT capture, oa/oA/oW
custom agenda commands) are gone with the GTD layer."
  (khalid/declare-prefix "o" "Org")
  (khalid/declare-prefix "oc" "clocks/contacts")

  (khalid/set-leader-keys
   "oc" 'org-clock-cancel
   "od" 'org-clock-display
   "oe" 'org-clock-modify-effort-estimate
   "og" 'org-clock-goto
   "oi" 'org-clock-in
   "ol" 'org-clock-in-last
   "oo" 'org-clock-out
   "or" 'org-clock-report
   "ov" 'org-resolve-clocks
   "of" 'khalid/org-agenda-find-file
   "oh" 'org-goto
   "ow" 'org-agenda-list
   "oz" 'org-agenda))

;; ====================
;; ORG
;; ====================

(use-package org
  :ensure nil
  :custom
  (org-directory "~/org")
  ;; Same choices as the PC (khalid-org.el):
  (org-agenda-start-on-weekday 6)          ;; week starts Friday
  (org-agenda-weekend-days '(5))
  (org-hide-emphasis-markers t)
  (org-use-property-inheritance '("effort" "category"))
  (org-log-into-drawer t)
  ;; One window: the phone screen has no room for a split agenda.
  (org-agenda-window-setup 'only-window)
  (org-agenda-sorting-strategy
   '((agenda time-up urgency-down category-keep)
     (todo urgency-down category-keep) (tags urgency-down category-keep)
     (search category-keep)))
  :config
  (setopt org-refile-targets '((org-agenda-files :regexp . "*")))
  (setq org-archive-location (concat org-directory "/archive.org::* From %s"))
  (keymap-set org-mode-map "C-<up>" 'org-shiftup)
  (keymap-set org-mode-map "C-<down>" 'org-shiftdown)
  (khalid/org-keys))

;; Declared HERE, not in the header: while byte-compiling this file,
;; use-package's preface loads Org at compile time (and org.el loads
;; ol.el with it, so the same trap catches ol's functions too)
;; (use-package-core.el: "If byte-compiling, pre-load the package so
;; all its symbols are in scope"), and every Org function defined by
;; that load without a prior autoload (org-entry-properties; NOT
;; org-entry-get, which is autoloaded) lands in
;; `byte-compile-noruntime-functions'.  A declare-function ABOVE the
;; load is undone by it ("might not be defined at runtime"); one
;; AFTER the load takes it back out.  CI's Emacs 29 caught this.
(declare-function org-entry-properties "org" (&optional pom which))
(declare-function org-entry-get "org" (pom property &optional inherit literal-nil))
(declare-function org-link-set-parameters "ol" (type &rest parameters))

;; ====================
;; ORG-DOCS (local packages -> git.khalidrafi.tech, fleet-pinned)
;; ====================

;; org-import is an org-docs dependency the PC loads from ~/org-import/;
;; the phone has no local copy, so the fleet installs it from the Gitea.  Its own
;; deps (plz, dash, s) come from ELPA/MELPA automatically.
(use-package org-import
  :after org
  :commands (org-import-markdown-as-org org-import-markdown-to-org))

;; Offline documentation reader (docs live under `org-docs-dir', same
;; ~/docs/ tree the PC uses; import commands are network-heavy, so the
;; reading keys below are what matters on the phone).  Keys mirror the
;; PC's "d..." leader set (khalid-org.el `use-package org-docs').
;;
;; `:after org', NOT `:after org-import': org-docs only reads org-import's
;; dynamic variables and calls its commands through autoloads (see the
;; "not required" note in org-docs.el), so nothing loads org-import at
;; startup.  Depending on it would defer this whole block -- including the
;; :init leader keys -- and C-c d* would stay unbound.
(use-package org-docs
  :after org
  :commands (org-docs-open org-docs-search org-docs-search-current-doc
             org-docs-find-file org-docs-find-file-current-doc
             org-docs-recentf org-docs-current-doc-recentf
             org-docs-doc-recentf org-docs-find-last-doc-file
             org-docs-import-devdocs org-docs-browse-source-url
             org-docs-update-id-locations)
  :custom
  (org-docs-dir "~/docs/")
  ;; org-docs calls these as `(funcall cmd doc-dir)', so bind the dir and
  ;; ask for the pattern -- built-in replacements for consult-ripgrep/
  ;; consult-fd (Consult dropped as bloat).
  (org-docs-search-command
   (lambda (dir) (rgrep (read-string "Regex to search in docs: ") dir)))
  (org-docs-find-file-command
   (lambda (dir) (find-name-dired (read-string "File pattern: ") dir)))
  :init
  (khalid/declare-prefix "d" "docs")
  (khalid/set-leader-keys
   "dO" 'devdocs-browser-open
   "do" 'org-docs-open
   "ds" 'org-docs-search
   "dS" 'org-docs-search-current-doc
   "df" 'org-docs-find-file
   "dF" 'org-docs-find-file-current-doc
   "dr" 'org-docs-recentf
   "dR" 'org-docs-current-doc-recentf
   "de" 'org-docs-doc-recentf
   "dl" 'org-docs-find-last-doc-file
   "dd" 'org-docs-import-devdocs
   "db" 'org-docs-browse-source-url
   "du" 'org-docs-update-id-locations)
  :config
  (add-to-list 'recentf-exclude org-docs-dir)
  ;; `dr'/'dR'/'de'/'dl' read the doc-local recent files list, which only
  ;; fills up while `org-docs-recentf-mode' records visits (PC does the same).
  (org-docs-recentf-mode +1))

;; ====================
;; ORG-ACTIVITY (ActivityWatch alternative: activity tracking -> Org)
;; ====================

;; The Android usage tracker moved OUT of this config and into its own
;; package, org-activity (Owner order, 2026-11-14).  org-activity-mode
;; samples the front buffer every 15 s and journals wall time as
;; ordinary Org CLOCK data under org-directory/org-activity/ -- one
;; entry per activity (project, Files:dir or Emacs:mode), one CLOCK
;; line per session -- so org-clock-report and the agenda read the
;; journal with org-activity itself unloaded.  Suspension gaps > 15 min
;; are never credited (no phantom pocket hours); state survives hard
;; process kills via a 5-min flush.  The same package also carries the
;; Android module (Usage Access screen-time import from a StayFree
;; export: M-x org-activity-android-refresh, newest CSV in Download/)
;; and a Linux system-window source; on the phone only the engine part
;; runs.  Honest scope: device-wide per-app screen time needs Usage
;; Access; `org-activity-android-refresh' prefers the native pull
;; (`android-usage-stats', available once the patched APK lane lands
;; -- see emacshell patches/emacs/) and falls back to a StayFree
;; export on stock builds (NATIVE-USAGE.org in the package).
(use-package org-activity
  :after org
  :commands (org-activity-report org-activity-open-journal
                                org-activity-toggle)
  :custom
  (org-activity-org-dir (expand-file-name "org-activity/" org-directory))
  :init
  (khalid/set-leader-keys
   "oa" 'org-activity-report
   "oj" 'org-activity-open-journal
   "oT" 'org-activity-toggle)
  :config
  (org-activity-mode +1))

;; ====================
;; HABITS (org-habit-extended — Loop Habit Tracker on plain Org
;; files, BUILT UPON the built-in org-habit module)
;; ====================

;; The habit tracker lives HERE, not in the emacshell APK (Owner
;; order 2026-11-18: personal packages belong to this repo).  Renamed
;; from loophabits and rebuilt ON TOP OF the built-in org-habit module
;; (Owner order, Discord 2026-12-05): every habit is a NATIVE
;; org-habit entry (TODO + STYLE=habit + SCHEDULED repeater + state
;; log lines), so org-agenda's built-in habit consistency graph works
;; out of the box -- plus all of Loop (iSoron/uhabits): yes/no,
;; measurable and at-most habits, flexible schedules, the real Loop
;; score and streak math, per-weekday stats, a 365-day history grid,
;; reminders, CSV/JSON export.  The elwidget org-habit-extended
;; home-screen widgets render the file straight onto the home screen
;; with tap-to-check marks and steppers.
(use-package org-habit-extended
  :commands (org-habit-extended org-habit-extended-start-reminders)
  :custom
  (org-habit-extended-file (expand-file-name "habits.org" org-directory))
  :init
  (khalid/set-leader-keys
   "oH" 'org-habit-extended          ; "oh" is org-goto; H for habits
   "oR" 'org-habit-extended-start-reminders)
  :config
  ;; Reminders ride org-habit-extended-notify-function (message +
  ;; optional Android notification); the checker runs every 60 s
  ;; while Emacs is alive, same as the widget poller.
  (org-habit-extended-start-reminders))

;; ====================
;; ANDROID EXTRAS (from ~/emacs-android/khalid-common.el)
;; ====================

;; tel: links open the Android dialer through Termux's `am'.
(org-link-set-parameters
 "tel"
 :follow (lambda (number)
           (start-process-shell-command
            "termux-dial"
            nil
            (concat "am start -a android.intent.action.DIAL -d tel:" number))))

(defun org-contacts--dial-number (number)
  "Dial NUMBER using Android's dialer via Termux.  Cleans for Tel URI."
  (let* ((cleaned (replace-regexp-in-string "[^+0-9*#]" "" number)))
    (start-process-shell-command
     "termux-dial" nil
     (concat "am start -a android.intent.action.DIAL -d tel:" cleaned))))

(defun org-contacts-dial-phone-at-point ()
  "Dial the number at point, preferring :TEL: then :item1.TEL:.
Uses Android's dialer via Termux."
  (interactive)
  (let* ((number (or (org-entry-get (point) "TEL")
                     (org-entry-get (point) "TEL;TYPE=\"voice,work\"")
                     (org-entry-get (point) "item1.TEL"))))
    (if number
        (org-contacts--dial-number number)
      (message "No usable phone number property found at point!"))))

(defun org-contacts-dial-any-phone-at-point ()
  "Interactively dial any TEL property on the entry at point.
Uses Termux's `am' command to open Android's dialer."
  (interactive)
  (let* ((all-props (org-entry-properties (point)))
         (tel-props
          (seq-filter
           (lambda (prop)
             (or (string-match-p "\\`TEL" (car prop))          ; TEL, TEL;TYPE=...
                 (string-match-p "\\`item[0-9]+\\.TEL\\'" (car prop)))) ; item1.TEL, etc.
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

;; ---------------------------------------------------------------------------
;; More fleet packages (Owner order, Discord 2026-12-05: add all the
;; relevant packages to the Android config): both are pure Elisp, so
;; they run on the phone exactly like on the PC (the PC's
;; personal/khalid-org.el carries the same two blocks).
;; ---------------------------------------------------------------------------

;; ox-astro: export Org trees to Astro content collections
;; (fleet-pinned in khalidmacs-pkgs.el).
(use-package ox-astro
  :after ox)

;; unslop: the slop tracker -- init the project ledger, review the
;; queue, cycle/mark items (fleet-pinned in khalidmacs-pkgs.el).
(use-package unslop
  :commands (unslop-init unslop-scan-files unslop-next
             unslop-review-queue unslop-mark-clean unslop-add-item))

(provide 'khalid-org)
;;; khalid-org.el ends here
