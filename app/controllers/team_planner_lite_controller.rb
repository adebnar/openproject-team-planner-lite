# Team Planner Lite - a clean-room, Community-Edition-friendly scheduling board.
#
# Two views:
#   /projects/:project_id/team_planner_lite  - per-member board for one project
#   /team_planner_lite                       - cross-project workload board
#
# Drag a card (or an undated chip) onto another row to reassign it. All writes
# go through API v3 with the user's session, so normal work-package permissions
# apply server-side. All reads use OpenProject visibility scopes.
class TeamPlannerLiteController < ApplicationController
  include ERB::Util

  menu_item :team_planner_lite
  menu_item :team_planner_lite_global, only: [:global]

  before_action :require_login, only: %i[index global]
  before_action :find_project, only: :index
  before_action :check_permission, only: :index

  # :index is checked by check_permission; :global scopes all data through
  # Project.visible / WorkPackage.visible; :script serves a static JS asset.
  authorization_checked! :index, :global
  no_authorization_required! :script

  # The JS is a same-origin static asset referenced via <script src>;
  # Rails' cross-origin-JS guard would otherwise reject non-XHR requests.
  skip_after_action :verify_same_origin_request, only: :script, raise: false

  DAYS = 14
  PALETTE = %w[#1A67A3 #35C53F #FF7448 #00B0F0 #F05823 #4C9E9E #7C5DC7 #C74A70].freeze

  def index
    @mode = :project
    setup_window
    render html: page_html.html_safe, layout: "base"
  end

  def global
    @mode = :global
    @project = nil
    setup_window
    render html: page_html.html_safe, layout: "base"
  end

  def script
    render plain: JS_SOURCE, content_type: "application/javascript"
  end

  private

  def setup_window
    @start = begin
      Date.parse(params[:start].to_s)
    rescue StandardError
      Date.current.beginning_of_week
    end
    @finish = @start + (DAYS - 1)
  end

  def find_project
    @project = Project.find_by(identifier: params[:project_id]) || Project.find(params[:project_id])
  end

  def check_permission
    allowed = if User.current.respond_to?(:allowed_in_project?)
                User.current.allowed_in_project?(:view_work_packages, @project)
              else
                User.current.allowed_to?(:view_work_packages, @project)
              end
    render_403 unless allowed
  end

  def work_packages
    @work_packages ||= begin
      base = @mode == :project ? @project.work_packages : WorkPackage.visible
      base.where(status_id: Status.where(is_closed: false).select(:id))
          .includes(:type, :status, :assigned_to, :project)
          .order(:start_date, :id)
    end
  end

  def rows
    principal_ids =
      if @mode == :project
        @project.users.map(&:id)
      else
        member_ids = Member.where(project_id: Project.visible.active.select(:id))
                           .distinct.pluck(:user_id)
        member_ids | work_packages.filter_map(&:assigned_to_id)
      end
    principals = Principal.where(id: principal_ids).to_a
    principals.reject! { |p| p.is_a?(User) && !p.active? }
    principals.sort_by! { |p| p.name.downcase }
    principals.map { |p| [p.id, p.name] } + [[nil, "Unassigned"]]
  end

  def span(wp)
    s = wp.start_date || wp.due_date
    e = wp.due_date || wp.start_date
    return nil if s.nil?
    return nil if e < @start || s > @finish

    [[s, @start].max, [e, @finish].min]
  end

  def color(wp)
    PALETTE[(wp.type_id || 0) % PALETTE.size]
  end

  def wp_href(wp)
    h(url_for(controller: "/work_packages", action: "show", id: wp.id, only_path: true))
  end

  def card(wp, s, e)
    col_a = (s - @start).to_i + 1
    col_b = (e - @start).to_i + 2
    title = h("##{wp.id} #{wp.subject} [#{wp.project.name}] - #{wp.status&.name} " \
              "(#{wp.start_date || '?'} to #{wp.due_date || '?'})")
    %(<a class="tpl-card" draggable="true" data-wp="#{wp.id}" href="#{wp_href(wp)}" title="#{title}"
        style="grid-column:#{col_a}/#{col_b};background:#{color(wp)}">##{wp.id} #{h(wp.subject)}</a>)
  end

  def chip(wp)
    %(<a class="tpl-chip" draggable="true" data-wp="#{wp.id}" href="#{wp_href(wp)}"
        style="border-left:4px solid #{color(wp)}"
        title="#{h(wp.subject)} [#{h(wp.project.name)}] (no dates in window)">##{wp.id} #{h(wp.subject)}</a>)
  end

  def weekend_gradient
    w = 100.0 / DAYS
    stops = (0...DAYS).map do |i|
      colr = (@start + i).on_weekend? ? "#eef1f5" : "transparent"
      "#{colr} #{(i * w).round(3)}%, #{colr} #{((i + 1) * w).round(3)}%"
    end
    "linear-gradient(90deg, #{stops.join(', ')})"
  end

  def row_stats(wps, cards_count)
    hours = wps.sum { |wp| wp.estimated_hours.to_f }
    undated = wps.size - cards_count
    parts = ["#{wps.size} open"]
    parts << "#{hours.round}h est." if hours.positive?
    parts << "#{undated} undated" if undated.positive?
    parts.join(" &middot; ")
  end

  def page_html
    by_assignee = work_packages.group_by(&:assigned_to_id)
    day_cells = (0...DAYS).map do |i|
      d = @start + i
      %(<div class="tpl-day#{d.on_weekend? ? ' wk' : ''}#{d == Date.current ? ' today' : ''}">#{d.strftime('%a')}<br>#{d.strftime('%-m/%-d')}</div>)
    end.join

    body = rows.map do |uid, name|
      wps = by_assignee[uid] || []
      cards, chips = [], []
      wps.each do |wp|
        sp = span(wp)
        sp ? cards << card(wp, *sp) : chips << chip(wp)
      end
      next nil if wps.empty? && uid.nil?

      %(<div class="tpl-row" data-user="#{uid}">
          <div class="tpl-name">#{h(name)}<br><span class="tpl-count">#{row_stats(wps, cards.size)}</span></div>
          <div class="tpl-lane">
            <div class="tpl-grid" style="background-image:#{weekend_gradient}">#{cards.join}</div>
            #{chips.any? ? %(<div class="tpl-unsched"><span class="tpl-lbl">No dates in window:</span>#{chips.join}</div>) : ''}
          </div>
        </div>)
    end.compact.join

    base = if @mode == :project
             url_for(controller: "/team_planner_lite", action: "index",
                     project_id: @project.identifier, only_path: true)
           else
             url_for(controller: "/team_planner_lite", action: "global", only_path: true)
           end
    scope_label = @mode == :project ? h(@project.name) : "All projects visible to you"
    nav = %(<div class="tpl-toolbar">
      <a class="button" href="#{base}?start=#{@start - DAYS}">&larr; Prev</a>
      <a class="button" href="#{base}">Today</a>
      <a class="button" href="#{base}?start=#{@start + DAYS}">Next &rarr;</a>
      <strong class="tpl-range">#{@start.strftime('%b %-d')} &ndash; #{@finish.strftime('%b %-d, %Y')}</strong>
      <span class="tpl-scope">#{scope_label}</span>
      <span class="tpl-hint">Drag a card onto another row to reassign it. Open work packages only.</span>
    </div>)

    <<~HTML
      <style>
        .tpl-toolbar{display:flex;align-items:center;gap:8px;margin:8px 0;flex-wrap:wrap}
        .tpl-range{margin-left:8px}
        .tpl-scope{color:#345;font-size:12px;background:#eef3f8;border-radius:10px;padding:2px 10px}
        .tpl-hint{color:#687076;font-size:12px}
        .tpl-head,.tpl-row{display:grid;grid-template-columns:200px 1fr;border-bottom:1px solid #e0e3e8}
        .tpl-days{display:grid;grid-template-columns:repeat(#{DAYS},1fr)}
        .tpl-day{font-size:11px;text-align:center;color:#556;padding:2px 0;border-left:1px solid #eef1f5}
        .tpl-day.wk{background:#eef1f5}
        .tpl-day.today{background:#d9ecf7;font-weight:bold}
        .tpl-name{padding:6px;font-weight:600;font-size:13px}
        .tpl-count{color:#889;font-weight:400;font-size:11px}
        .tpl-row.tpl-over{outline:2px dashed #1A67A3;outline-offset:-2px;background:#f2f8fc}
        .tpl-grid{display:grid;grid-template-columns:repeat(#{DAYS},1fr);grid-auto-rows:24px;gap:3px 0;min-height:34px;padding:4px 0}
        .tpl-card{color:#fff;border-radius:4px;font-size:11px;line-height:24px;padding:0 6px;overflow:hidden;
                  white-space:nowrap;text-overflow:ellipsis;cursor:grab;text-decoration:none}
        .tpl-card:hover{filter:brightness(1.1);color:#fff;text-decoration:none}
        .tpl-unsched{padding:2px 0 6px;display:flex;gap:4px;flex-wrap:wrap;align-items:center}
        .tpl-lbl{font-size:11px;color:#889}
        .tpl-chip{font-size:11px;background:#f4f5f7;border-radius:3px;padding:1px 6px;cursor:grab;text-decoration:none;color:#333}
      </style>
      #{nav}
      <div class="tpl-head"><div class="tpl-name"></div><div class="tpl-days">#{day_cells}</div></div>
      #{body}
      <script src="/team_planner_lite.js" defer></script>
    HTML
  end

  JS_SOURCE = <<~JS
    document.addEventListener('dragstart', function (e) {
      var c = e.target.closest && e.target.closest('[data-wp]');
      if (c) e.dataTransfer.setData('text/wp', c.dataset.wp);
    });
    document.querySelectorAll('.tpl-row').forEach(function (row) {
      row.addEventListener('dragover', function (e) { e.preventDefault(); row.classList.add('tpl-over'); });
      row.addEventListener('dragleave', function () { row.classList.remove('tpl-over'); });
      row.addEventListener('drop', async function (e) {
        e.preventDefault();
        row.classList.remove('tpl-over');
        var id = e.dataTransfer.getData('text/wp');
        if (!id) return;
        var uid = row.dataset.user;
        var meta = document.querySelector('meta[name="csrf-token"]');
        var headers = { 'Content-Type': 'application/json', 'X-Requested-With': 'XMLHttpRequest' };
        if (meta) headers['X-CSRF-TOKEN'] = meta.content;
        try {
          var wp = await fetch('/api/v3/work_packages/' + id, { credentials: 'same-origin', headers: headers })
            .then(function (r) { return r.json(); });
          var body = { lockVersion: wp.lockVersion,
                       _links: { assignee: { href: uid ? '/api/v3/users/' + uid : null } } };
          var res = await fetch('/api/v3/work_packages/' + id, {
            method: 'PATCH', credentials: 'same-origin', headers: headers, body: JSON.stringify(body)
          });
          if (res.ok) { location.reload(); }
          else { var err = await res.json(); alert('Update failed: ' + (err.message || res.status)); }
        } catch (ex) { alert('Update failed: ' + ex); }
      });
    });
  JS
end
