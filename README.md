<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/redmine-friendly/brand/main/assets/logos/logo-dark.svg">
  <img alt="Redmine Friendly" src="https://raw.githubusercontent.com/redmine-friendly/brand/main/assets/logos/logo-light.svg" width="260">
</picture>

# Redmine Friendly Checklists

Simple issue checklists for Redmine 6 and 7: one-click ticking, per-item history, optional assignee and due date per item.

[![Release](https://img.shields.io/github/v/release/redmine-friendly/redmine_friendly_checklists?color=C93630)](https://github.com/redmine-friendly/redmine_friendly_checklists/releases/latest)
![Redmine 6.0, 6.1 and 7.0](https://img.shields.io/badge/Redmine-6.0%20%7C%206.1%20%7C%207.0-142B49)
[![License: GPL-2.0](https://img.shields.io/github/license/redmine-friendly/redmine_friendly_checklists?color=52647A)](LICENSE)

**[Documentation](https://redmine-friendly.github.io/checklists/)**: installation, usage and settings with screenshots.

It works on its own; no other plugin is required.

![Issue checklist with two sections, two ticked items, and assignees and due dates on two open items](https://raw.githubusercontent.com/redmine-friendly/redmine_friendly_checklists/main/docs/images/issue-checklist.png)

The picture uses demo data and the [Redmine Friendly Theme](https://github.com/redmine-friendly/redmine_friendly_theme).

## Features

- Checklist block under the issue description: add items with Enter, paste a list to add many at once; the "+ Heading" button (or a line `# Heading`, hash followed by a space) creates a section.
- One-click ticking; hover a ticked item to see who ticked it and when.
- Inline editing, drag and drop reordering, optional assignee and due date per item.
- Every change is recorded in the issue history, merged per user within 5 minutes.
- Optional e-mail to the assignee when an item is assigned to them.
- Checklist editor in the new issue form; copying an issue copies the item texts.
- Issue list column "Checklist" (done/total) and filters "Checklist" and "Checklist item assignee".
- The issue search also matches the text of checklist items and headings.
- Optional rules: issue % Done follows the checklist, and issues with unticked items cannot be closed.
- JSON REST API.
- English and Czech translations.

## Requirements

- Redmine 6.0, 6.1 or 7.0; tested on 6.1.5 and 7.0.4
- PostgreSQL (tested); other databases supported by Redmine are not tested yet

No additional gems are needed.

## Download

Get the latest release zip (`redmine_friendly_checklists-X.Y.Z.zip`) from the [releases page](https://github.com/redmine-friendly/redmine_friendly_checklists/releases/latest). The zip contains the plugin directory, ready to unpack. Alternatively clone this repository; a release is a tag `vX.Y.Z`.

## Installation

1. Put the plugin into `REDMINE_ROOT/plugins/` so that the directory is named exactly `redmine_friendly_checklists`. Either unpack the release zip there, or clone the repository:

   ```sh
   cd REDMINE_ROOT/plugins
   git clone https://github.com/redmine-friendly/redmine_friendly_checklists.git
   ```

2. Run the plugin migration from `REDMINE_ROOT`:

   ```sh
   bundle exec rake redmine:plugins:migrate NAME=redmine_friendly_checklists RAILS_ENV=production
   ```

3. Precompile assets if your installation does so (`bundle exec rake assets:precompile RAILS_ENV=production`), then restart Redmine.

## Activation

The plugin is enabled right after installation, but nobody sees a checklist until a role has the permissions:

1. Go to Administration > Roles and permissions and open a role (or use the permissions report).
2. In the *Issue tracking* section tick the checklist permissions the role should have (see below).
3. Open any issue in a project with the *Issue tracking* module: the checklist block is under the description.

Optionally review the settings in Administration > Plugins > Redmine Friendly Checklists > Configure.

## Permissions

| Permission | Allows |
|---|---|
| View checklists (`view_friendly_checklists`) | see checklists, the list column, filters, checklist history and search matches |
| Tick checklist items (`done_friendly_checklists`) | tick and untick items |
| Manage checklists (`edit_friendly_checklists`) | add, edit, reorder, assign, set due dates and delete items |

The assignee of an item can always tick it, as long as they can view the checklist.

## Configuration

Administration > Plugins > Redmine Friendly Checklists > Configure:

- **Enabled**: master switch. When it is off, the checklist block, list column, filters and checklist history lines are hidden and the checklist endpoints return 404. No data is lost.
- **% Done from checklist** (`auto_done_ratio`, on by default): the issue % Done follows the ticked items (headings excluded), rounded down to Redmine's % Done step (Administration > Settings > Issue tracking, "Done ratio options interval", default 10 %). Not applied when % Done comes from the issue status or from subtasks, or when the tracker has the % Done field disabled.
- **Do not close issues with unticked items** (`block_closing`, on by default): closing such an issue fails in the form, bulk edit and REST API (422). Administrators can always close; a copy that keeps the original's status (e.g. a project copy) is not blocked, while a copy set to a closed status different from the original's is blocked. A non-admin e-mail reply with "Status: Closed" (status override allowed for incoming mail) is rejected as a whole (comment included) while unticked items exist.
- **Mail the item assignee** (`notify_assignee`, on by default): when an item gets a new assignee, the user (or each member of the assigned group) gets an e-mail with the item text, due date and a link to the issue; several items assigned at once arrive in one e-mail. Not sent to whoever made the change, to users who cannot see the checklist, or to users with e-mail notifications set to none. Requires "Issue updated" or "Assignee updated" in Administration > Settings > Email notifications.

The two rules were off by default up to 0.4.0. An installation with saved plugin settings keeps them; a rule key missing there means off.

## Upgrade

Replace the plugin directory with the new version, run the migration command from the installation steps again, precompile assets if you do so, and restart Redmine. Read `CHANGELOG.md` first: a new version may turn on a setting by default.

## Uninstallation

1. Remove the plugin's table (this deletes all checklist items):

   ```sh
   bundle exec rake redmine:plugins:migrate NAME=redmine_friendly_checklists VERSION=0 RAILS_ENV=production
   ```

2. Delete `plugins/redmine_friendly_checklists` and restart Redmine.

To hide checklists without losing data, switch off **Enabled** in the plugin settings instead.

## REST API

JSON only. Requires Administration > Settings > API > "Enable REST web service"; authenticate with a Redmine API key (`X-Redmine-API-Key` header, `?key=`, or HTTP Basic).

| Method | Path | Body | Success |
|---|---|---|---|
| GET | `/issues/:issue_id/checklists.json` | - | 200 `{"checklists":[ITEM,...]}` ordered by position |
| POST | `/issues/:issue_id/checklists.json` | `{"checklist":{"subject":"A","is_done":false,"position":1,"is_section":false}}` | 201 `{"checklist":ITEM}` |
| PUT / PATCH | `/checklists/:id.json` | `{"checklist":{"subject":"B","is_done":true,"position":2}}` (any subset) | 204 |
| DELETE | `/checklists/:id.json` | - | 204 |

`ITEM` contains `id, issue_id, subject, is_done, is_section, position, assigned_to_id, due_date, done_by_id, done_at, created_at, updated_at` (times ISO 8601 UTC; `null` where empty). `position` is 1-based and clamped to the list. `is_done: true` on create adds the item and ticks it in the same history entry; it needs both the manage and the tick permission, otherwise the request gets 403 and nothing is created. `is_done` and `is_section` must be booleans (`true/false`, `1/0`, `"true"/"false"`). Unknown keys are ignored.

Errors: 400 malformed JSON body, 401 missing or invalid key, 403 no write permission, 404 plugin disabled or issue/item not found or not visible, 422 `{"errors":[...]}` for bad shapes, a blank subject, ticking a section or exceeding 500 items per issue. Error texts are in the language of the API key user; use the HTTP status for error handling, not the message text. The same permissions and history apply as in the UI.

```sh
curl -H "X-Redmine-API-Key: $KEY" https://redmine.example/issues/123/checklists.json
curl -X POST -H "X-Redmine-API-Key: $KEY" -H 'Content-Type: application/json' \
     -d '{"checklist":{"subject":"Order hardware","position":1}}' https://redmine.example/issues/123/checklists.json
curl -X PUT -H "X-Redmine-API-Key: $KEY" -H 'Content-Type: application/json' \
     -d '{"checklist":{"is_done":true}}' https://redmine.example/checklists/456.json
```

## Related projects

- [Redmine Friendly Support](https://github.com/redmine-friendly/redmine_friendly_support): with the theme, shows the checklist in the issue drawer and in the quick issue popup; its live search also matches checklist items.
- [Redmine Friendly My Work](https://github.com/redmine-friendly/redmine_friendly_my_work): personal tasks can have a checklist, which is copied to the issue when the task is converted.
- [Redmine Friendly Theme](https://github.com/redmine-friendly/redmine_friendly_theme): the theme of the same family.

None of them is required: the plugin works on its own and with any theme.

## Development

Run the test suite from `REDMINE_ROOT` against a test database:

```sh
bundle exec rake redmine:plugins:test NAME=redmine_friendly_checklists RAILS_ENV=test
```

`test/browser/` holds an optional Playwright smoke test for a running instance; see its README.

## Contributing

Bug reports and ideas are welcome in [issues](https://github.com/redmine-friendly/redmine_friendly_checklists/issues). Please read the [contributing guide](https://github.com/redmine-friendly/.github/blob/main/CONTRIBUTING.md) first.

## License

GNU General Public License v2, see `LICENSE`. Copyright notice in `NOTICE`.

---

Part of the [Redmine Friendly](https://github.com/redmine-friendly) ecosystem.
