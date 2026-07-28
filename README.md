# OpenProject Team Planner Lite

A lightweight, Community-Edition-friendly team scheduling board for
[OpenProject](https://www.openproject.org/). A clean-room alternative to the
Enterprise team planner — no Enterprise token required, no core modifications.

## Features

- **Project board** — `Project menu → Team planner (lite)`: one row per project
  member, one column per day (two-week window), open work packages drawn as
  bars spanning their start–due dates. Work packages without dates appear as
  chips per person.
- **Cross-project workload board** — in the global sidebar and the modules
  drawer (the same places the Enterprise team planner appears): every user
  across all projects visible to you, with per-person stats (open work
  package count, estimated hours, undated count) — spot who is overloaded
  and who has capacity. Data is scoped by OpenProject's normal visibility
  rules, so non-admins only see what they are allowed to see.
- **Drag and drop** — drop a card on another person's row to reassign; drop it
  on a specific day to reschedule (duration preserved); drop an undated chip
  on a day to schedule it. Milestones move their date. Works identically on
  both boards (document-level delegation, immune to Turbo navigation).
- **Editable detail side panel** — click any card to open a slide-in panel
  without leaving the board: edit subject, status, assignee (limited to the
  project's assignable members), priority, start/due dates, and the markdown
  description, then Save; plus read-only author, created/updated, estimated
  and spent hours, % done, version, category, and parent. Cmd/Ctrl-click
  still opens the full work-package view. Updates go through API v3 with
  your session, so work-package permissions and validations are enforced
  server-side and reported verbatim.
- Prev / Today / Next navigation, weekend shading, today-column highlight,
  work-package type colors from your instance configuration, member avatars,
  sticky day header.

## Requirements

- OpenProject >= 14 (tested on 17.x, Community Edition)
- No additional gems, no database migrations, no frontend build

## Installation

OpenProject plugins are Ruby gems loaded via a `Gemfile.plugins` file in the
OpenProject application root.

### Packaged / manual installations

Create (or extend) `Gemfile.plugins` in the OpenProject app root:

```ruby
group :opf_plugins do
  gem "openproject-team_planner_lite",
      git: "https://github.com/adebnar/openproject-team-planner-lite.git",
      branch: "main"
end
```

Then:

```bash
bundle config set --local deployment false
bundle install
bundle config set --local deployment true
# restart OpenProject
```

No asset precompilation is needed — the plugin has no asset-pipeline files.

### Docker (all-in-one image)

Build a custom image with the plugin baked in (see `docker/` in this repo):

```dockerfile
FROM openproject/openproject:17

COPY . /app/vendor/openproject-team_planner_lite
COPY docker/Gemfile.plugins /app/Gemfile.plugins

RUN cd /app && \
    bundle config set --local deployment false && \
    bundle install && \
    bundle config set --local deployment true
```

```bash
docker build -t my-openproject-with-tpl:17 -f docker/Dockerfile .
# then run my-openproject-with-tpl:17 instead of openproject/openproject:17
```

After restart the plugin appears under **Administration → Plugins** as
`openproject-team_planner_lite`.

## Permissions

- The project board requires the `view_work_packages` permission in that
  project.
- The global board requires login; all data is filtered through
  `Project.visible` / `WorkPackage.visible` for the current user.
- Reassignment is an API v3 `PATCH`, so it succeeds only for users allowed to
  edit the work package.

## Non-goals

This is deliberately not a clone of the Enterprise team planner (no live
calendar widget, no in-place updates without a page refresh, no Angular
integration, no saved views). If you need those,
[buy an Enterprise license](https://www.openproject.org/enterprise-edition/) —
it also funds OpenProject's development.

## License

GPL-3.0, same as OpenProject. See [LICENSE](LICENSE).

This is an independent community plugin. It is not affiliated with, endorsed
by, or supported by OpenProject GmbH. "OpenProject" is a trademark of
OpenProject GmbH; the name is used here only to indicate compatibility, per
the standard `openproject-*` plugin gem naming convention.
