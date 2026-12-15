# Browser smoke test (Playwright)

Checks the checklist UI on a running Redmine instance (38 checks: block, sections, paste (including Markdown task markers, NBSP and lone CR), tick and tooltip, history merging, inline edit, assignee and due date, drag and drop, delete, edit conflicts, new issue form, copy, list column and filters, permissions, Atom, plugin switch, double-click, offline, "+ Heading" button and heading mode, no focus on page load, add field and checkbox unlock when response handling fails, one submit handler after tracker change, assignee popover Esc and focus return).

Not part of the Rails test suite and not part of the public package.

## Prerequisites on the target instance

- Users `fcl_editor` (view/done/edit checklist + edit issues), `fcl_viewer` (view checklist), `fcl_blind` (view issues only), `fcl_admin` (administrator), all with the same password.
- Project `FCL_PROJECT` (default `fcl-smoke`) where these users are members; optionally a second project whose name contains `FCL_PROJECT2_NAME` (default `smoke test 2`).
- Two fresh issues in that project (`FCL_ISSUE`, `FCL_ISSUE2`) - the test adds data to them.

## Run

```sh
npm i playwright@1.56          # once, in any directory; then point NODE_PATH at its node_modules
FCL_BASE=https://redmine.example \
FCL_PASSWORD_FILE=/path/to/password.txt \
FCL_ISSUE=605 FCL_ISSUE2=606 \
FCL_LEGACY_ISSUE=579 \
NODE_PATH=/path/to/node_modules node test/browser/smoke.js            # all checks
NODE_PATH=/path/to/node_modules node test/browser/smoke.js 10,11      # only checks starting with 10 / 11
```

Screenshots go to `test/browser/shots/`, results to `test/browser/results.json` (both git-ignored). The local login form may be hidden by a single sign-on button; the script fills and submits it via JavaScript.
