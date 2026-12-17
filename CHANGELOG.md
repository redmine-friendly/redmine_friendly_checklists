# Changelog

## [Unreleased]

## [0.6.1] - 2026-12-17

- Tested with Redmine 7.0; the test suite runs there too (Minitest 6).
- Fallback colours without the theme follow the new Redmine Friendly palette (navy).

## [0.6.0] - 2026-10-27

- Mail to the item assignee: when a checklist item gets a new assignee, the user (or each member of the assigned group) gets an email with the item text, due date and a link to the issue; several items assigned at once arrive in one email. New setting "Mail the item assignee", **on by default - after upgrading, assignees start receiving these emails**. Respects the Redmine email notification events ("Issue updated" or "Assignee updated") and the user's "no events" preference; never sent to whoever made the change or to users who cannot see the checklist.
- Search: the "Issues" search also matches the text of checklist items and headings, for users with `view_friendly_checklists` in the issue's project. Not used for "Search titles only" or "Search only in files"; with "All words" the words must be in one item, as core does for notes.

## [0.5.0] - 2026-10-20

- Compatible with the `additionals` and `additional_tags` plugins: the `Issue#copy_from`, `IssueQuery` and `QueriesHelper#column_value` patches are applied in `after_initialize`, after their `alias_method` chains, so they no longer recurse forever (`SystemStackError`).
- The settings "% Done from checklist" (`auto_done_ratio`) and "Do not close issues with unticked items" (`block_closing`) are on by default (recommended setup). Installations with saved plugin settings keep them; a key missing there still means off.
- The "+ Heading" button is as tall as the single-line add field and its label is centred: it no longer inherits Redmine's fixed 24px button height.

## [0.4.0] - 2026-10-14

- New setting "% Done from checklist": the issue % Done follows the ticked checklist items (headings excluded), rounded down to Redmine's % Done step ("Done ratio options interval"), and is shown in the issue history with the checklist change. Not applied when % Done comes from the issue status or from subtasks, or when the tracker has the % Done field disabled. Ticking on the issue page also updates % Done in the edit form and in the issue attributes; since the value lies on the step grid, the form offers it and saving the issue keeps it.
- New setting "Do not close issues with unticked items": closing such an issue fails in the form, bulk edit and REST API (422); administrators can always close. A copy that keeps the original's status (e.g. a project copy) is not blocked; a copy set to a closed status different from the original's is. A non-admin e-mail reply with "Status: Closed" (status override allowed for incoming mail) is rejected as a whole (comment included) while unticked items exist.
- Pasting a list removes Markdown task markers (`- [ ] text`, `* [x] text`); `[x]` does not tick the item. Non-breaking spaces become normal spaces and a lone carriage return (`\r`) splits lines, so lists pasted from mail or other apps come out clean.
- Error messages of the checklist block and of the REST API are in the user's language (e.g. invalid date, a section cannot be ticked, a value must be true or false). `FriendlyChecklists::Invalid` carries a translation key; its `message` stays in English.
- The add field, the "+ Heading" button and a checkbox no longer stay disabled when handling the server response fails.
- Assignee popover: Esc closes it also from the list of people, and focus returns to the assignee button (also after choosing a person with Enter, which no longer reopens the popover).
- New issue form: changing tracker or project no longer adds another submit handler to the form.

## [0.3.0] - 2026-10-05

- Opening an issue no longer puts the cursor into the checklist add field (Redmine's default focus) and no longer scrolls the page down to it.
- "+ Heading" button next to the add field (issue block and new issue form): saves the field as one section, or with an empty field switches to heading mode (Enter saves, Esc cancels).
- Draft text in the add field survives refreshes of the checklist block (ticking, deleting or reordering other items).
- Enter in the add field ignores IME composition also in the new issue form and in older Safari (keyCode 229).

## [0.2.0] - 2026-10-05

- JSON REST API on the legacy checklist paths (`/issues/:issue_id/checklists.json`, `/checklists/:id.json`): list, create (with position and done state), update subject / done / position, delete; same permissions, history and limits as the UI.
- Public download package (release zip with the plugin runtime).

## [0.1.0] - 2026-10-01

- Checklist block under the issue description: items, sections (`# heading`, hash followed by a space; `#1234 text` stays an item), multi-line paste, drag to reorder, inline edit.
- One-click ticking with who and when; the checkbox is disabled while its request is in flight, so a double-click sends one request; retries of the same target state write no extra history.
- Every checklist change refreshes the issue lock version on the same page, so editing the issue right after ticking causes no conflict; other open tabs still get the standard conflict.
- Optional assignee (watches the issue) and due date per item.
- Per-item history with 5 minute merging; mistaken toggles are kept; no mails.
- Issue list column "Checklist" and filters; hidden from users without view permission (history, REST, Atom, mail).
- Copy of an issue carries item texts only (exact text, also for items starting with `#`, `- `, `* ` or `[`); new issue form has the editor.
- Import from the legacy redmine_checklists plugin with audit and verification; legacy history lines render as sentences.
