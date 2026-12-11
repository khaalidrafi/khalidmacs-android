;;; khalidmacs-pkgs.el --- khalidmacs-android package fleet -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Khalid Rafi

;; Author: GLM 5.3 <glm-5.3@z.ai>
;;         Khalid Rafi <khaalidrafi@gmail.com>
;; Keywords: local

;;; Commentary:

;; The khaalidrafi package fleet for Android — every package here is
;; Android-capable (org.gnu.emacs app or Termux Emacs).  Packages are
;; pinned through `package-vc-selected-packages' and installed with
;; M-x khalidmacs-android-pkgs-install (or package-vc-install-selected-packages);
;; nothing is fetched at load time.
;;
;; The heart is the org-activity goals feature (Owner order
;; 2026-11-29): agenda TODOs declare which app activities count
;; towards them,
;;
;;   * TODO Read a book
;;     :PROPERTIES:
;;     :ACTIVITY_REGEX: ReadEra|Moon\+Reader
;;     :ACTIVITY_GOAL:  15
;;     :END:
;;
;; and every sync clocks today's matched Usage Access minutes onto
;; the entry and marks it DONE at the goal — the phone use IS the
;; completion.

;;; Code:

(declare-function org-activity-mode "org-activity" (&optional arg))
(declare-function org-activity-goals-mode "org-activity-goals" (&optional arg))
(declare-function org-activity-goals-sync "org-activity-goals" ())
(declare-function org-activity-widget-register "org-activity-widget" ())
(declare-function package-vc-install-selected-packages "package-vc" (&optional pkgs))

(defvar package-vc-selected-packages)

(defgroup khalidmacs-android-pkgs nil
  "The khaalidrafi package fleet on Android."
  :group 'khalidmacs)

(defconst khalidmacs-android-pkgs--fleet
  '((org-activity . (:url "https://github.com/khaalidrafi/org-activity.git"
                     :rev "ff20bd0e762ae9d50d1dd205c0f974e19ac44324"))
    (telega . (:url "https://github.com/zevlg/telega.el"
               ;; Termux's libtd is 1.8.50; the next telega commit
               ;; raises the minimum to 1.8.52 (see personal/khalid-comm.el).
               :rev "ff06f58364375c96477561f265e3dbf55a8ad231"))
    (telega-org . (:url "https://github.com/khaalidrafi/telega-org.git"
                  :rev "2c9c500a2aade9fe4f106edebc786c390c614145"))
    (emacs-purple . (:url "https://github.com/khaalidrafi/emacs-purple.git"))
    (lark-org . (:url "https://github.com/khaalidrafi/lark-org.git"
               ;; e894073: the history-pagination fix (page_token
               ;; was fetched but never sent back, so page 1
               ;; repeated) + android $PREFIX detection (branch
               ;; ai/pagination-android, 2026-12-11).
               :rev "e894073e71b9e1b9b5e64c7e0feac53d7a9b1a17"))
    (org-roam-lite-ui . (:url "https://github.com/khaalidrafi/org-roam-lite-ui.git"))
    (org-roadmap . (:url "https://github.com/khaalidrafi/org-roadmap.git"))
    (org-learn . (:url "https://github.com/khaalidrafi/org-learn.el.git"))
    (agent-org . (:url "https://github.com/khaalidrafi/agent-org.git"))
    (org-awqat . (:url "https://github.com/khaalidrafi/org-awqat.git"))
    (org-islam . (:url "https://github.com/khaalidrafi/org-islam.git"))
    (org-import . (:url "https://github.com/khaalidrafi/org-import.git"))
    (org-auto . (:url "https://github.com/khaalidrafi/org-auto.git"))
    (org-habit-extended . (:url "https://github.com/khaalidrafi/org-habit-extended.git"))
    (org-docs . (:url "https://git.khalidrafi.tech/org-docs.git"))
    (agent-connect . (:url "https://git.khalidrafi.tech/agent-connect.git"))
    (gptel . (:url "https://github.com/karthink/gptel.git"))
    (meow . (:url "https://github.com/meow-edit/meow.git"))
    (surround . (:url "https://github.com/ganmacs/surround.el.git"))
    (vertico . (:url "https://github.com/minad/vertico.git"))
    (orderless . (:url "https://github.com/oantolin/orderless.git"))
    (marginalia . (:url "https://github.com/minad/marginalia.git"))
    (ox-astro . (:url "https://github.com/khaalidrafi/ox-astro.git"))
    (unslop . (:url "https://github.com/khaalidrafi/unslop.el.git"))
    ;; Home-screen widgets (org-activity charts on the launcher).
    (elwidget . (:url "https://github.com/khaalidrafi/elwidget.git")))
  "The Android package fleet, as `package-vc-selected-packages' entries.
The :rev pins are the ones the bundled personal config was written
against (personal/*.el carries no :vc blocks: package-vc installs
only ever run through `khalidmacs-android-pkgs-install', never at
load or compile time).")

(defun khalidmacs-android-pkgs-register ()
  "Merge the fleet into `package-vc-selected-packages' (idempotent).
Existing entries for the same package are replaced; entries for
other packages are kept untouched."
  (when (boundp 'package-vc-selected-packages)
    (dolist (spec khalidmacs-android-pkgs--fleet)
      (setq package-vc-selected-packages
            (cons spec (assq-delete-all (car spec)
                                        package-vc-selected-packages))))))

;;;###autoload
(defun khalidmacs-android-pkgs-install ()
  "Install every fleet package that is missing."
  (interactive)
  (require 'package-vc)
  (khalidmacs-android-pkgs-register)
  (package-vc-install-selected-packages))

(khalidmacs-android-pkgs-register)
(with-eval-after-load 'package-vc
  (khalidmacs-android-pkgs-register))

;; ---------------------------------------------------------------------
;; Activity tracking + goals (the ReadEra -> TODO DONE loop)
;; ---------------------------------------------------------------------
(with-eval-after-load 'org-activity
  (require 'org nil t)
  (org-activity-mode 1)
  ;; Credit matched app usage to agenda TODOs every 5 minutes.
  (org-activity-goals-mode 1)
  ;; The goals rows source: Usage Access journal (emacshell bridge,
  ;; patched-Emacs primitive, or a CSV/JSON import).
  (require 'org-activity-android nil t))

;; Home-screen widgets: register the org-activity widgets once both
;; elwidget and org-activity are around.
(with-eval-after-load 'elwidget
  (require 'org-activity-widget nil t)
  (org-activity-widget-register))

(provide 'khalidmacs-pkgs)
;;; khalidmacs-pkgs.el ends here
