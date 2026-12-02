;;; early-init.el --- Standalone Android Emacs early init -*- lexical-binding: t; -*-

;;; Code:

(unless (getenv "PREFIX")
  (setenv "PREFIX" "/data/data/com.termux/files/usr"))

(defun conc-prefix (&rest path-parts)
  "Return path constructed from PREFIX environment variable and PATH-PARTS."
  (apply #'concat (getenv "PREFIX") path-parts))

(defvar termux-bin (conc-prefix "/bin"))

(let ((cur-path (getenv "PATH")))
  (unless (and cur-path (member termux-bin (parse-colon-path cur-path)))
    (setenv "PATH"
            (if (and cur-path (not (string= "" cur-path)))
                (format "%s:%s" termux-bin cur-path)
              termux-bin))))

(add-to-list 'exec-path termux-bin)

;;; early-init.el ends here
