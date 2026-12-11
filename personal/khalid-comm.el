;;; khalid-comm.el --- Telega, Lark, Discord & Notmuch for Android  -*- lexical-binding: t -*-

;; -*- mode: emacs-lisp; lexical-binding: t -*-

;; Trimmed port of the PC personal/khalid-comm.el (telega, lark-org,
;; notmuch and now Discord via emacs-purple; mu4e stays on the PC).
;;
;; Differences from the PC, forced by the device:
;; - telega is pinned in the fleet (khalidmacs-pkgs.el; no Guix
;;   emacs-telega here);
;;   `telega-server-libs-prefix' points at Termux $PREFIX, where tdlib
;;   rides `pkg install libtd' (1.8.69 ships include/td/telegram/
;;   td_json_client.h + lib/libtdjson.so -- verified against the
;;   aarch64 index 2026-11-05; there is NO `telega' package) and
;;   telega-server is built in Emacs with `M-x telega-server-build'.
;; - telega-org, the Org outline for the chat list, is fleet-pinned from
;;   its PUBLIC GitHub mirror (pinned 2c9c500, the Android-certification
;;   HEAD; code unchanged since the ORG-CHAT-STANDARD v1.1 sync) and
;;   opened with a command rather than a mode hook (see below).  The
;;   Gitea origin flaps (Radicle 500s), so nothing here points at it
;;   any more.
;; - lark-org rides the same law for Lark Messenger (Owner 2026-11-07
;;   #hq: "update emacs android with comms pkgs"): fleet-pinned from the
;;   PUBLIC GitHub mirror (f95e4ac, the v0.2 Android-compat law HEAD)
;;   and opened with commands.  Its backend is the Lark Open Platform
;;   REST API over url.el -- pure elisp, no daemon, no Termux build.
;;   One-time Lark app setup: `lark-org-app-id' + the app secret in
;;   auth-source (see the block below).
;; - PRIVATE repos (telega-lite, emacs-purple) cannot ride package-vc (anon
;;   clones fail, CI included): they are cloned on demand into ~/comm by
;;   `khalid/clone-comm-extras' (needs the ~/.git-askpass credentials
;;   init.el already wires) and loaded only when the checkout exists.
;; - Discord rides along since 2026-11-04 (Owner: "They MUST be ready to
;;   use on Android Emacs with Termux").  The elim daemon and the
;;   purple-discord plugin are BUILT ON DEVICE per
;;   ~/comm/emacs-purple/USAGE-ANDROID.org -- Termux is bionic libc, PC
;;   binaries never load here.
;; - The PC's evil key snippets are omitted; meow's motion state on
;;   `telega-root-mode' (see khalid-keybindings.el) gives the j/k browsing.
;; - notmuch is configured for mail reading over the Termux notmuch binary.

;;; Code:

;; Declared for the compiler: these belong to telega / telega-org /
;; notmuch (fleet packages, never present at byte-compile time on a
;; fresh checkout -- the guards below keep the load-time behavior).
(defvar telega-use-images)
(defvar telega-emoji-use-images)
(defvar telega-server-libs-prefix)
(defvar telega-symbol-heavy-checkmark)
(defvar telega-database-dir)
(defvar telega-accounts)
(defvar telega-chat-bidi-display-reordering)
(defvar telega-chat-input-markups)
(defvar telega-load-hook)
(defvar libpurple-daemon-path)
(defvar notmuch-search-oldest-first)
(defvar notmuch-search-result-format)
(defvar notmuch-fcc-dirs)
(defvar notmuch-show-logo)
(defvar message-send-mail-function)
(defvar smtpmail-smtp-server)
(defvar smtpmail-smtp-service)
(defvar smtpmail-stream-type)
(defvar smtpmail-smtp-user)
(declare-function telega-server-live-p "telega" ())
(declare-function telega "telega" (&optional arg))
(declare-function telega-chat-with "telega" (chat))
(declare-function telega-chat-get "telega" (id &optional buffer))
(declare-function telega-org-list "telega-org" ())
(declare-function telega-lite-mode "telega-lite" (&optional arg))
(declare-function telega-adblock-mode "telega-adblock" (&optional arg))
(declare-function telega-org-jump-to-unread "telega-org" ())
;; Defined in the bundled khalid-keybindings.el (loads first).
(declare-function khalid/declare-prefix nil (prefix name &rest more))
(declare-function khalid/set-leader-keys nil (key def &rest bindings))

;; Common config between desktop and phone
(khalid/declare-prefix "x" "execute")

;; Guarded-clone loader for the PRIVATE comm repos (telega-lite,
;; emacs-purple): cloned on demand from the GitHub mirrors, loaded only
;; when the checkout already exists, so a fresh boot (and CI) never
;; touches the network for them and never fails on auth.

(defgroup khalid-comm nil
  "Telega, Discord and notmuch on Android (khalid-comm.el)."
  :group 'comm)

(defcustom khalid-comm-extras-dir (expand-file-name "~/comm")
  "Directory holding the private comm repos on the phone."
  :type 'directory
  :group 'khalid-comm)

(defun khalid/clone-comm-extras ()
  "Clone telega-lite and emacs-purple into `khalid-comm-extras-dir'.
One-time setup; needs the ~/.git-askpass credentials init.el wires.
After cloning emacs-purple, build the daemon per its USAGE-ANDROID.org."
  (interactive)
  (dolist (spec '(("telega-lite" . "https://github.com/khaalidrafi/telega-lite.git")
                  ("emacs-purple" . "https://github.com/khaalidrafi/emacs-purple.git")))
    (let ((dir (expand-file-name (car spec) khalid-comm-extras-dir)))
      (if (file-directory-p dir)
          (message "%s already present" dir)
        (make-directory khalid-comm-extras-dir t)
        (call-process "git" nil "*khalid-clone*" t "clone" (cdr spec) dir)
        (message "cloned %s" dir)))))

;; telega-lite: touch/weak-device tweaks (README.org explains the
;; no-fork design; the hook keeps telega itself unloaded at startup).
(let ((lite-dir (expand-file-name "telega-lite" khalid-comm-extras-dir)))
  (when (file-directory-p lite-dir)
    (add-to-list 'load-path lite-dir)
    (autoload 'telega-lite-mode "telega-lite" nil t)
    (autoload 'telega-touch-mode "telega-lite" nil t)
    (add-hook 'telega-load-hook #'telega-lite-mode)))

(use-package telega
  ;; Pinned to the newest commit whose `telega-tdlib-min-version' (1.8.44)
  ;; still fits Termux's libtd (currently 1.8.50).  The next commit,
  ;; "Support for TDLib 1.8.52" (952841ca...), raises the minimum to 1.8.52,
  ;; which 1.8.50 fails; newer commits need 1.8.66+.  Bump this revision
  ;; only when `pkg upgrade libtd' lands a libtd new enough.  Check the
  ;; live minimum at:
  ;;   curl -s https://raw.githubusercontent.com/zevlg/telega.el/master/telega.el \
  ;;     | grep telega-tdlib-min-version
  :commands (telega)
  :init
  ;; No images/emoji bitmaps on the phone: much faster rendering over
  ;; mobile data (PC khalid-comm.el + ~/emacs-android both do this).
  (setq telega-use-images nil)
  (setq telega-emoji-use-images nil)

  (defun khalid/telega-open-khalids-shell (arg)
    (interactive "P")
    (unless (telega-server-live-p)
      (telega 1)
      (sleep-for 2))
    (telega-chat-with (telega-chat-get (if arg "-1002534038305" ;; open english channel
                                         "-1002317220500"))))

  (defun khalid/telega-open-freshorama ()
    (interactive)
    (unless (telega-server-live-p)
      (telega 1)
      (sleep-for 2))
    (if (get-buffer "◀[Freshorama Website]")
        (switch-to-buffer "◀[Freshorama Website]")
      (telega-chat-with (telega-chat-get -1003745676900))))

  (khalid/set-leader-keys
   "xt" 'telega
   "tf" 'khalid/telega-open-freshorama
   "tk" 'khalid/telega-open-khalids-shell)

  :config
  ;; tdlib + telega-server live in Termux's $PREFIX (set in early-init.el),
  ;; same as ~/emacs-android's `(setq telega-server-libs-prefix (get-prefix))'.
  (setq telega-server-libs-prefix (getenv "PREFIX"))

  (setq telega-symbol-heavy-checkmark "󰄰")
  (setq telega-database-dir (expand-file-name "~/telega-data/"))
  (setq telega-accounts (list
                         (list "usernameofkhalid" 'telega-database-dir telega-database-dir)
                         (list "account2" 'telega-database-dir
                               (expand-file-name "account2" telega-database-dir))))

  (setq telega-chat-bidi-display-reordering t)

  (setopt telega-chat-input-markups '("markdown2" "org"))

  ;; MELPA's telega keeps the adblock minor mode in contrib/, which its
  ;; autoloads do not cover (Guix's emacs-telega does), so require it.
  (require 'telega-adblock)
  (telega-adblock-mode 1))

;; The Org chat list: same no-fork shape, but fleet-pinned from the PUBLIC
;; GitHub mirror and pinned (Gitea flaps; CI must stay reproducible).
;; It is command-driven, not a mode hook: `telega-org-list' draws the
;; root buffer as an Org outline.  Loading the file is what installs its
;; own `with-eval-after-load' telega update hooks, so the autoload is
;; the only setup needed here; leader "tt" (telega group, next to
;; "tf"/"tk") opens it and "tn" jumps to the next unread chat.
(use-package telega-org
  :after telega
  :commands (telega-org-list telega-org-jump-to-unread)
  :init
  (khalid/set-leader-keys
   "tt" 'telega-org-list
   "tn" 'telega-org-jump-to-unread))

;; Lark Messenger: the same Org outline law (ORG-CHAT-STANDARD v1.1)
;; with its own backend -- the Lark Open Platform REST API over
;; url.el.  Pure elisp, so unlike Discord it needs NO daemon and NO
;; Termux build, and like telega-org it rides the public fleet pin
;; (f95e4ac carries the Android-compat law; see README * Android /
;; touch).  One-time setup, per README * Setup: create a Lark app with
;; im:message scopes, set `lark-org-app-id', and store the app secret
;; in auth-source:
;;   machine lark-org login app-secret password <secret>
;; The secret and the cached tenant token stay in memory only.  Until
;; the app id is set, `lark-org' fails loudly at the first call -- it
;; never half-opens a broken list.  Leader "l" group: "ll" opens the
;; chat list, "ln" jumps to the first unread entry (list or view); the
;; list's own verbs (RET/g/j/n/p/q + tap) come with the package.
(use-package lark-org
  :commands (lark-org lark-org-jump-unread)
  :init
  (khalid/declare-prefix "l" "lark")
  (khalid/set-leader-keys
   "ll" 'lark-org
   "ln" 'lark-org-jump-unread))

;; lark-cli from the pack (Owner order, Discord 2026-12-11: "bundle
;; lark-cli with Khalidmacs Android"): the official Lark CLI is a
;; static linux-arm64 Go binary shipped INSIDE this pack (same
;; directory as this file -- ~/.emacs.d/site-lisp/khalidmacs/).  On
;; first boot it is installed into $PREFIX/bin once; afterwards
;; `lark-org-cli-login' + route `cli' complete the one-time setup.
;; Non-arm64 devices (or a pack without the binary) fall back to
;; M-x lark-org-cli-install, the in-Emacs downloader.
(defvar lark-org-route)
(defvar lark-org-cli-program)

(defun khalidmacs-lark-cli-install-from-pack ()
  "Install the bundled lark-cli binary into $PREFIX/bin (idempotent).
Returns non-nil when `lark-cli' is executable, whichever way it got
there -- bundled copy, earlier install, or a system package."
  (interactive)
  (let* ((prefix (or (getenv "PREFIX")
                     (expand-file-name "usr" "~/")))
         (bin-dir (expand-file-name "bin" prefix))
         (dest (expand-file-name "lark-cli" bin-dir))
         (pack-dir (file-name-directory (or load-file-name
                                             buffer-file-name)))
         (bundled (and pack-dir
                       (expand-file-name "lark-cli" pack-dir))))
    (cond ((executable-find "lark-cli") t)
          ((not (and bundled (file-exists-p bundled)))
           (message "khalidmacs: no bundled lark-cli; use M-x lark-org-cli-install")
           nil)
          (t
           (make-directory bin-dir t)
           (copy-file bundled dest t)
           (set-file-modes dest #o755)
           (message "khalidmacs: lark-cli installed to %s" dest)
           (executable-find "lark-cli")))))

;; Run once the pack is loaded (window-setup time in the app); a
;; standalone Termux Emacs load is equally fine -- it is a no-op when
;; lark-cli already runs.
(when (and (eq system-type 'android)
           (fboundp 'khalidmacs-lark-cli-install-from-pack))
  (khalidmacs-lark-cli-install-from-pack))

;; Route `cli' (the user-identity route: no app id / app secret) and
;; make sure $PREFIX/bin is visible to `executable-find' before
;; lark-org ever resolves the program.
(when (eq system-type 'android)
  (let* ((prefix (or (getenv "PREFIX")
                     (expand-file-name "usr" "~/")))
         (bin-dir (expand-file-name "bin" prefix)))
    (unless (member bin-dir (parse-colon-path (getenv "PATH")))
      (setenv "PATH" (concat bin-dir path-separator (getenv "PATH"))))
    (add-to-list 'exec-path bin-dir)
    ;; lark-org defers every backend call, so this is safe at load:
    ;; it only picks the default route.
    (setq-default lark-org-route 'cli)))

;; Org link type for telega.  On the PC this comes from Guix's
;; emacs-telega-contrib; on the phone it exists only if the MELPA telega
;; build shipped it, so require it softly after org loads.
(with-eval-after-load 'org
  (require 'ol-telega nil t))

;; ====================
;; DISCORD via emacs-purple (libpurple elim daemon, built on device)
;; ====================
;; One-time, in Termux (see ~/comm/emacs-purple/USAGE-ANDROID.org):
;;   create ~/.git-askpass (must print the PAT when called with "Password")
;;   M-x khalid/clone-comm-extras RET           ; clones the private repos
;;   cd ~/comm/emacs-purple && bash scripts/bootstrap-termux.sh
;;     (libpurple is NOT a Termux package -- the bootstrap builds it from
;;      source, then the purple-discord plugin + the elim daemon)
;; The elisp side below loads only when the checkout exists.  The daemon
;; path points at the clone so `libpurple-start' finds the binary.
(let ((purple-dir (expand-file-name "emacs-purple" khalid-comm-extras-dir)))
  (when (file-directory-p purple-dir)
    (add-to-list 'load-path purple-dir)
    (setq libpurple-daemon-path (expand-file-name "elim" purple-dir))
    (autoload 'libpurple-start "libpurple-discord" nil t)
    (autoload 'libpurple-stop "libpurple-discord" nil t)
    (autoload 'libpurple-add-account "libpurple-discord" nil t)
    (autoload 'libpurple-connect "libpurple-discord" nil t)
    (autoload 'libpurple-disconnect "libpurple-discord" nil t)
    (autoload 'libpurple-send-message "libpurple-discord" nil t)
    (autoload 'libpurple-list-accounts "libpurple-discord" nil t)
    (autoload 'libpurple-show-chat-buffer "libpurple-discord" nil t)
    (autoload 'emacs-purple-org-render "emacs-purple-org" nil t)
    (autoload 'emacs-purple-org-view-render "emacs-purple-org" nil t)
    (autoload 'emacs-purple-org-jump-unread "emacs-purple-org" nil t)
    (khalid/declare-prefix "d" "discord")
    (khalid/set-leader-keys
     "dd" 'libpurple-start
     "dc" 'libpurple-connect
     "dm" 'libpurple-send-message
     "dl" 'emacs-purple-org-render
     "dv" 'emacs-purple-org-view-render
     "dn" 'emacs-purple-org-jump-unread
     "db" 'libpurple-show-chat-buffer)))

;; ====================
;; NOTMUCH over IMAP (Android email client)
;; ====================

;; Mail on the phone is NOTMUCH + IMAP (Owner order 2026-11-18: "I use
;; notmuch with IMAP, not Gnus"), in three pieces:
;;
;;   1. mbsync (isync) pulls IMAP into the ~/mail Maildirs
;;      (Termux: `pkg install mbsync notmuch`; config below).
;;   2. notmuch indexes ~/mail and is the reader (this section).
;;   3. smtpmail sends through the account's SMTP server.
;;
;; Credentials for both mbsync and smtpmail live in ~/.authinfo
;; (chmod 600); mbsync reads them via PassCmd (config template in
;; ~/.mbsyncrc below).  The Emacs side stays version-controlled here;
;; only ~/.mbsyncrc and ~/.notmuch-config are per-device files.
;;
;; ~/.mbsyncrc template (one account; extend with more Channels):
;;
;;   IMAPAccount main
;;   Host imap.example.com
;;   User you@example.com
;;   PassCmd "python3 -c 'import netrc; print(netrc.netrc().hosts[\"imap.example.com\"][2])'"
;;   SSLType IMAPS
;;
;;   IMAPStore main-remote
;;   Account main
;;
;;   MaildirStore main-local
;;   Path ~/mail/
;;   Inbox ~/mail/INBOX
;;   SubFolders Verbatim
;;
;;   Channel main
;;   Far :main-remote:
;;   Near :main-local:
;;   Patterns *
;;   Create Both
;;   Expunge Both
;;   SyncState *
;;
;; ~/.notmuch-config: database.path=~/mail (or `notmuch new` once
;; inside ~/mail and it writes the config).  Then M-x khalid/mail-sync
;; or the "m S" leader key pulls + indexes; reading is fully offline.
(use-package notmuch
  :commands (notmuch notmuch-mua-new-mail)
  :init
  (khalid/declare-prefix "m" "mail")
  (khalid/set-leader-keys
   "mm" 'notmuch
   "mc" 'notmuch-mua-new-mail
   "ms" 'notmuch-search
   "mf" 'notmuch-refresh-this-buffer
   "mS" 'khalid/mail-sync
   "mN" 'khalid/mail-new)
  :config
  (setq notmuch-search-oldest-first nil
        ;; Folder names in the search/tree views.
        notmuch-search-result-format
        '(("date" . "%12s ") ("authors" . "%-20s ")
          ("subject" . "%s ") ("tags" . "(%s)"))
        ;; Fcc into the sent folder mbsync keeps in sync.
        notmuch-fcc-dirs "sent"
        notmuch-show-logo nil)
  (with-eval-after-load 'org
    (require 'ol-notmuch nil t)))

(defun khalid/mail-sync ()
  "Pull IMAP into ~/mail (mbsync) and index it (notmuch new)."
  (interactive)
  (let ((mbsync (executable-find "mbsync"))
        (notmuch (executable-find "notmuch")))
    (unless mbsync
      (user-error "mbsync not on PATH; pkg install mbsync (Termux)"))
    (unless notmuch
      (user-error "notmuch not on PATH; pkg install notmuch (Termux)"))
    (message "mbsync -a ...")
    (set-process-sentinel
     (start-process "khalid-mail-sync" "*khalid-mail-sync*"
                    mbsync "-a")
     (lambda (_proc _event)
       (message "mbsync done; notmuch new ...")
       (start-process "khalid-notmuch-new" "*khalid-mail-sync*"
                      notmuch "new")))))

(defun khalid/mail-new ()
  "Run `notmuch new' alone (quick index refresh after file changes)."
  (interactive)
  (let ((notmuch (executable-find "notmuch")))
    (unless notmuch
      (user-error "notmuch not on PATH; pkg install notmuch (Termux)"))
    (start-process "khalid-notmuch-new" "*khalid-mail-sync*"
                   notmuch "new")))

;; Sending: smtpmail over the account's submission server, SSL/465,
;; credentials from ~/.authinfo (machine smtp.example.com login
;; you@example.com port 465 password APP-PASSWORD).
(with-eval-after-load 'message
  (setq message-send-mail-function 'smtpmail-send-it
        smtpmail-smtp-server "smtp.example.com"   ; per-device; ~/.authinfo
        smtpmail-smtp-service 465
        smtpmail-stream-type 'ssl
        smtpmail-smtp-user nil))                ; from ~/.authinfo

(provide 'khalid-comm)
;;; khalid-comm.el ends here
