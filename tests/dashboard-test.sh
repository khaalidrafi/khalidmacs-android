#!/usr/bin/env bash
# dashboard-test.sh -- render the khalidmacs dashboard under batch
# Emacs with a synthetic org file scheduled TODAY and check the output.
set -euo pipefail
EMACS="${EMACS:-emacs}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${DIR}/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

SCHEDULED_DATE="$(date +%Y-%m-%d)"
cat > "${WORK}/today.org" <<EOF
* TODO Take the medicine
SCHEDULED: <${SCHEDULED_DATE}>
* TODO Read a book
* DONE Already done
EOF

"${EMACS}" -Q --batch -L "${ROOT}" \
  --eval "(setq org-agenda-files (list \"${WORK}/today.org\")
            recentf-list (list \"${WORK}/today.org\" \"/tmp/x.el\" \"/tmp/y.el\" \"/tmp/z.el\" \"/tmp/w.el\" \"/tmp/v.el\" \"/tmp/u.el\"))" \
  --eval '(progn (require (quote khalidmacs-dashboard))
           (let ((buf (khalidmacs-dashboard-get)))
             (princ (with-current-buffer buf (buffer-substring (point-min) (point-max))))))' \
  > "${WORK}/out.txt" 2> "${WORK}/err.txt" || { cat "${WORK}/err.txt"; exit 1; }

cat "${WORK}/out.txt"
echo "===== assertions ====="
grep -q "KHALIDMACS\| _  ___" "${WORK}/out.txt" || { echo "FAIL: banner missing"; exit 1; }
grep -q "Take the medicine" "${WORK}/out.txt" || { echo "FAIL: scheduled item missing"; exit 1; }
grep -q "2 open TODOs" "${WORK}/out.txt" || { echo "FAIL: open-TODO count wrong (should be 2)"; exit 1; }
if grep -q "Already done" "${WORK}/out.txt"; then echo "FAIL: DONE entry leaked into agenda"; exit 1; fi
grep -q "TODAY" "${WORK}/out.txt" || { echo "FAIL: TODAY section missing"; exit 1; }
grep -q "open TODOs" "${WORK}/out.txt" || { echo "FAIL: todo count missing"; exit 1; }
echo "DASHBOARD_TEST_OK"
