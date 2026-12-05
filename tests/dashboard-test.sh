#!/usr/bin/env bash
# dashboard-test.sh -- render the khalidmacs dashboard under batch
# Emacs with a synthetic org file (scheduled TODAY + UNDATED TODOs --
# the TODO section must show both) and the pinned org-awqat (the
# Salah engine), then check the output: prayer times, the Arabic
# Hijri date, the TODO section, the agenda and the banner.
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

# The pinned org-awqat.el: the dashboard's Salah-times engine,
# fetched at the pin exactly like the overlay does.
awqat_repo="$(sed -n 's/^repo=//p' "${ROOT}/app/pins/org-awqat.txt")"
awqat_commit="$(sed -n 's/^commit=//p' "${ROOT}/app/pins/org-awqat.txt")"
awqat_dir="${WORK}/org-awqat"
mkdir -p "${awqat_dir}"
git init -q "${awqat_dir}"
git -C "${awqat_dir}" remote add origin "${awqat_repo}"
git -C "${awqat_dir}" fetch --depth 1 origin "${awqat_commit}"
git -C "${awqat_dir}" checkout -q FETCH_HEAD
[ -s "${awqat_dir}/org-awqat.el" ] || { echo "error: org-awqat.el missing at the pin" >&2; exit 1; }

TZ=Asia/Dhaka "${EMACS}" -Q --batch -L "${ROOT}" -L "${awqat_dir}" \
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
# The TODO section: undated TODOs show up too (Read a book has NO
# date) -- and DONE entries never leak into it.
grep -q "Read a book" "${WORK}/out.txt" || { echo "FAIL: undated TODO missing from the TODO section"; exit 1; }
if grep -q "Already done" "${WORK}/out.txt"; then echo "FAIL: DONE entry leaked into the dashboard"; exit 1; fi
grep -q "2 open TODOs" "${WORK}/out.txt" || { echo "FAIL: open-TODO count wrong (should be 2)"; exit 1; }
grep -q "TODAY" "${WORK}/out.txt" || { echo "FAIL: TODAY section missing"; exit 1; }
grep -q "TODO" "${WORK}/out.txt" || { echo "FAIL: TODO section missing"; exit 1; }
# Salah times (the bundled org-awqat, Dhaka defaults): all six names
# render.  (TZ=Asia/Dhaka above makes the times realistic; the
# next-prayer marker/countdown depends on the wall clock, so only
# the six names are asserted.)
for prayer in Fajr Sunrise Dhuhr Asr Maghrib Isha; do
  grep -q "${prayer}" "${WORK}/out.txt" || { echo "FAIL: ${prayer} time missing"; exit 1; }
done
# The Hijri date written IN ARABIC (the هـ marker and an
# Arabic-Indic digit).
grep -q "هـ" "${WORK}/out.txt" || { echo "FAIL: Arabic Hijri marker missing"; exit 1; }
grep -qP "[\x{0660}-\x{0669}]" "${WORK}/out.txt" || { echo "FAIL: Arabic-Indic digits missing"; exit 1; }
echo "DASHBOARD_TEST_OK"
