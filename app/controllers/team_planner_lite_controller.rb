# Team Planner Lite - a clean-room, Community-Edition-friendly scheduling board.
#
# Two views:
#   /projects/:project_id/team_planner_lite  - per-member board for one project
#   /team_planner_lite                       - cross-project workload board
#
# Interactions (all writes via API v3 with the user's session, so normal
# work-package permissions apply server-side):
#   - drag a card onto another row               -> reassign
#   - drag a card onto a specific day of a row   -> reassign + reschedule
#                                                   (duration preserved)
#   - drag an undated chip onto a day            -> schedule it there
#   - click a card/chip                          -> detail side panel (no
#                                                   navigation away)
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
  PALETTE = %w[#1A67A3 #35C53F #F05823 #00B0F0 #FF7448 #4C9E9E #7C5DC7 #C74A70].freeze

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

  # => [[id, name, api_href], ..., [nil, "Unassigned", nil]]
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
    principals.map { |p| [p.id, p.name, principal_href(p)] } + [[nil, "Unassigned", nil]]
  end

  def principal_href(principal)
    case principal
    when Group then "/api/v3/groups/#{principal.id}"
    when PlaceholderUser then "/api/v3/placeholder_users/#{principal.id}"
    else "/api/v3/users/#{principal.id}"
    end
  end

  def span(wp)
    s = wp.start_date || wp.due_date
    e = wp.due_date || wp.start_date
    return nil if s.nil?
    return nil if e < @start || s > @finish

    [[s, @start].max, [e, @finish].min]
  end

  def color(wp)
    wp.type&.color&.hexcode.presence || PALETTE[(wp.type_id || 0) % PALETTE.size]
  end

  def wp_href(wp)
    h(url_for(controller: "/work_packages", action: "show", id: wp.id, only_path: true))
  end

  def wp_title(wp)
    h("##{wp.id} #{wp.subject} [#{wp.project.name}] - #{wp.status&.name} " \
      "(#{wp.start_date || '?'} to #{wp.due_date || '?'})")
  end

  def card(wp, s, e)
    col_a = (s - @start).to_i + 1
    col_b = (e - @start).to_i + 2
    c = color(wp)
    milestone = wp.type&.is_milestone? ? %(<span class="tpl-mile" style="color:#{c}">&#9670;</span>) : ""
    %(<a class="tpl-card" draggable="true" data-wp="#{wp.id}" href="#{wp_href(wp)}" title="#{wp_title(wp)}"
        style="grid-column:#{col_a}/#{col_b}">
        <span class="tpl-bar" style="background:#{c}"></span>#{milestone}
        <span class="tpl-type" style="color:#{c}">#{h(wp.type&.name.to_s.upcase)}</span>
        <span class="tpl-subj">#{h(wp.subject)}</span></a>)
  end

  def chip(wp)
    %(<a class="tpl-chip" draggable="true" data-wp="#{wp.id}" href="#{wp_href(wp)}"
        style="border-left:3px solid #{color(wp)}" title="#{wp_title(wp)}">##{wp.id} #{h(wp.subject)}</a>)
  end

  def day_bg
    w = 100.0 / DAYS
    stops = (0...DAYS).map do |i|
      d = @start + i
      colr = if d == Date.current then "#e8f2fc"
             elsif d.on_weekend? then "#f6f7f9"
             else "transparent"
             end
      "#{colr} #{(i * w).round(3)}%, #{colr} #{((i + 1) * w).round(3)}%"
    end
    "linear-gradient(90deg, #{stops.join(', ')})"
  end

  def avatar(uid, name)
    if uid.nil?
      %(<span class="tpl-av tpl-av-none">?</span>)
    else
      initials = name.split.first(2).map { |w| w[0] }.join.upcase
      hue = name.sum { |ch| ch.ord } % 360
      %(<span class="tpl-av" data-uid="#{uid}" style="background-color:hsl(#{hue},40%,44%)">#{h(initials)}</span>)
    end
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
      klass = +"tpl-day"
      klass << " wk" if d.on_weekend?
      klass << " today" if d == Date.current
      %(<div class="#{klass}"><span class="w">#{d.strftime('%a').upcase}</span><span class="n">#{d.day}</span></div>)
    end.join

    body = rows.map do |uid, name, uhref|
      wps = by_assignee[uid] || []
      cards, chips = [], []
      wps.each do |wp|
        sp = span(wp)
        sp ? cards << card(wp, *sp) : chips << chip(wp)
      end
      next nil if wps.empty? && uid.nil?

      %(<div class="tpl-row" data-user="#{uid}" data-uhref="#{uhref}">
          <div class="tpl-name">#{avatar(uid, name)}
            <div class="tpl-who"><span class="tpl-nm">#{h(name)}</span>
            <span class="tpl-count">#{row_stats(wps, cards.size)}</span></div>
          </div>
          <div class="tpl-lane">
            <div class="tpl-grid" style="background-image:#{day_bg}">#{cards.join}</div>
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
      <a class="button" href="#{base}?start=#{@start - DAYS}"><span class="button--text">&larr; Prev</span></a>
      <a class="button" href="#{base}"><span class="button--text">Today</span></a>
      <a class="button" href="#{base}?start=#{@start + DAYS}"><span class="button--text">Next &rarr;</span></a>
      <span class="tpl-range">#{@start.strftime('%b %-d')} &ndash; #{@finish.strftime('%b %-d, %Y')}</span>
      <span class="tpl-scope">#{scope_label}</span>
      <span class="tpl-hint">Drag to reassign &middot; drop on a day to reschedule &middot; click for details</span>
    </div>)

    <<~HTML
      <style>
        .tpl-toolbar{display:flex;align-items:center;gap:8px;margin:8px 0 12px;flex-wrap:wrap}
        .tpl-range{font-size:16px;font-weight:700;margin-left:8px;color:#333}
        .tpl-scope{color:#1A5A96;font-size:12px;background:#eaf3fb;border-radius:12px;padding:3px 12px;font-weight:600}
        .tpl-hint{color:#8b949e;font-size:12px;margin-left:auto}
        .tpl-board{border:1px solid #dfe3e8;border-radius:8px;overflow:hidden;background:#fff}
        .tpl-head,.tpl-row{display:grid;grid-template-columns:220px 1fr}
        .tpl-head{position:sticky;top:0;z-index:5;background:#fff;border-bottom:1px solid #dfe3e8}
        .tpl-row{border-bottom:1px solid #ecf0f3}
        .tpl-row:last-child{border-bottom:none}
        .tpl-row:hover{background:#fafbfc}
        .tpl-days{display:grid;grid-template-columns:repeat(#{DAYS},1fr)}
        .tpl-day{display:flex;flex-direction:column;align-items:center;gap:1px;padding:6px 0 5px;border-left:1px solid #f0f2f5}
        .tpl-day .w{font-size:9px;letter-spacing:.5px;color:#8b949e;font-weight:600}
        .tpl-day .n{font-size:13px;color:#333;font-weight:600;line-height:20px;min-width:20px;text-align:center}
        .tpl-day.wk{background:#f6f7f9}
        .tpl-day.today .n{background:#1A67A3;color:#fff;border-radius:50%}
        .tpl-name{display:flex;align-items:center;gap:10px;padding:8px 10px;border-right:1px solid #ecf0f3;min-width:0}
        .tpl-who{min-width:0}
        .tpl-nm{display:block;font-weight:600;font-size:13px;color:#333;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
        .tpl-count{display:block;color:#8b949e;font-size:11px;margin-top:1px}
        .tpl-av{width:30px;height:30px;border-radius:50%;color:#fff;display:flex;align-items:center;justify-content:center;
                font-size:11px;font-weight:700;flex:none;background-size:cover;background-position:center}
        .tpl-av.has-img{color:transparent}
        .tpl-av-none{background:#c3c9d0}
        .tpl-row.tpl-over{outline:2px dashed #1A67A3;outline-offset:-2px;background:#f2f8fc}
        .tpl-grid{display:grid;grid-template-columns:repeat(#{DAYS},1fr);grid-auto-rows:32px;gap:4px 0;min-height:46px;padding:7px 0}
        .tpl-card{display:flex;align-items:center;gap:5px;margin:0 2px;background:#fff;border:1px solid #dfe3e8;border-radius:6px;
                  box-shadow:0 1px 2px rgba(9,30,66,.10);color:#333;font-size:11px;text-decoration:none;cursor:grab;
                  overflow:hidden;white-space:nowrap;padding-right:6px}
        .tpl-card:hover{box-shadow:0 3px 8px rgba(9,30,66,.18);color:#333;text-decoration:none;transform:translateY(-1px)}
        .tpl-bar{width:4px;align-self:stretch;flex:none;border-radius:6px 0 0 6px}
        .tpl-mile{font-size:12px;flex:none}
        .tpl-type{font-size:9px;font-weight:700;letter-spacing:.4px;flex:none}
        .tpl-subj{overflow:hidden;text-overflow:ellipsis;font-weight:500}
        .tpl-unsched{padding:0 8px 8px;display:flex;gap:5px;flex-wrap:wrap;align-items:center}
        .tpl-lbl{font-size:11px;color:#8b949e}
        .tpl-chip{font-size:11px;background:#fff;border:1px solid #dfe3e8;border-radius:4px;padding:2px 7px;cursor:grab;
                  text-decoration:none;color:#333;box-shadow:0 1px 2px rgba(9,30,66,.06)}
        .tpl-chip:hover{box-shadow:0 2px 5px rgba(9,30,66,.15);color:#333;text-decoration:none}
        .tpl-backdrop{position:fixed;inset:0;background:rgba(9,30,66,.3);z-index:600}
        .tpl-panel{position:fixed;top:0;right:0;bottom:0;width:480px;max-width:92vw;background:#fff;z-index:601;
                   box-shadow:-6px 0 24px rgba(9,30,66,.2);padding:16px 20px;overflow-y:auto;
                   transform:translateX(100%);transition:transform .18s ease}
        .tpl-panel.open{transform:none}
        .tpl-panel-head{display:flex;justify-content:space-between;align-items:center;margin-bottom:6px}
        .tpl-panel-id{font-size:12px;font-weight:700;color:#8b949e;letter-spacing:.4px;text-transform:uppercase}
        .tpl-panel-close{border:none;background:none;font-size:26px;line-height:1;cursor:pointer;color:#556}
        .tpl-panel-subject{font-size:18px;margin:0 0 12px;color:#222}
        .tpl-panel-meta{display:grid;grid-template-columns:110px 1fr;gap:6px 10px;font-size:13px;margin-bottom:14px}
        .tpl-panel-meta .k{color:#8b949e}
        .tpl-panel-meta .v{color:#333;font-weight:500}
        .tpl-panel-desc{border-top:1px solid #ecf0f3;padding-top:12px;font-size:13px;color:#333;margin-bottom:16px}
        .tpl-panel-desc img{max-width:100%}
      </style>
      #{nav}
      <div class="tpl-board" data-start="#{@start.iso8601}" data-days="#{DAYS}">
        <div class="tpl-head"><div class="tpl-name"></div><div class="tpl-days">#{day_cells}</div></div>
        #{body}
      </div>
      <script src="/team_planner_lite.js" defer></script>
    HTML
  end

  JS_SOURCE = <<~JS
    (function () {
      var board = document.querySelector('.tpl-board');
      if (!board) return;
      var DAYS = parseInt(board.dataset.days, 10) || 14;
      var START = board.dataset.start;

      function addDays(iso, n) {
        var d = new Date(iso + 'T00:00:00Z');
        d.setUTCDate(d.getUTCDate() + n);
        return d.toISOString().slice(0, 10);
      }
      function diffDays(a, b) {
        return Math.round((new Date(b + 'T00:00:00Z') - new Date(a + 'T00:00:00Z')) / 86400000);
      }
      function headers() {
        var h = { 'Content-Type': 'application/json', 'X-Requested-With': 'XMLHttpRequest' };
        var meta = document.querySelector('meta[name="csrf-token"]');
        if (meta) h['X-CSRF-TOKEN'] = meta.content;
        return h;
      }
      function getWp(id) {
        return fetch('/api/v3/work_packages/' + id, { credentials: 'same-origin', headers: headers() })
          .then(function (r) { return r.json(); });
      }
      async function patchWp(id, body) {
        var res = await fetch('/api/v3/work_packages/' + id, {
          method: 'PATCH', credentials: 'same-origin', headers: headers(), body: JSON.stringify(body)
        });
        if (res.ok) { location.reload(); }
        else {
          var err = await res.json().catch(function () { return {}; });
          alert('Update failed: ' + (err.message || res.status));
        }
      }
      function isMilestone(wp) { return Object.prototype.hasOwnProperty.call(wp, 'date'); }

      // --- drag & drop: reassign (row) + reschedule (day within the grid) ---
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
          var dayIdx = null;
          var grid = row.querySelector('.tpl-grid');
          if (grid) {
            var r = grid.getBoundingClientRect();
            if (e.clientX >= r.left && e.clientX <= r.right && e.clientY >= r.top && e.clientY <= r.bottom) {
              dayIdx = Math.min(DAYS - 1, Math.max(0, Math.floor((e.clientX - r.left) / r.width * DAYS)));
            }
          }
          try {
            var wp = await getWp(id);
            var body = { lockVersion: wp.lockVersion,
                         _links: { assignee: { href: row.dataset.uhref || null } } };
            if (dayIdx !== null) {
              var day = addDays(START, dayIdx);
              if (isMilestone(wp)) {
                body.date = day;
              } else {
                var dur = (wp.startDate && wp.dueDate) ? diffDays(wp.startDate, wp.dueDate) : 0;
                body.startDate = day;
                body.dueDate = addDays(day, dur);
              }
            }
            await patchWp(id, body);
          } catch (ex) { alert('Update failed: ' + ex); }
        });
      });

      // --- detail side panel (click a card/chip; stays on the board) ---
      var backdrop = null, panel = null;
      function closePanel() {
        if (panel) { panel.remove(); panel = null; }
        if (backdrop) { backdrop.remove(); backdrop = null; }
      }
      function esc(s) {
        var d = document.createElement('span');
        d.textContent = s == null ? '' : String(s);
        return d.innerHTML;
      }
      function linkTitle(wp, rel) {
        return (wp._links && wp._links[rel] && wp._links[rel].title) || '-';
      }
      function hoursOf(iso) {
        if (!iso) return null;
        var m = iso.match(/P(?:(\\d+)D)?(?:T(?:(\\d+(?:\\.\\d+)?)H)?)?/);
        if (!m) return null;
        var h = (parseInt(m[1] || 0, 10) * 24) + parseFloat(m[2] || 0);
        return h > 0 ? h : null;
      }
      async function openPanel(id) {
        closePanel();
        var wp = await getWp(id);
        function metaRow(k, v) { return '<div class="k">' + esc(k) + '</div><div class="v">' + esc(v) + '</div>'; }
        var dates = isMilestone(wp) ? esc(wp.date || '-')
                  : esc(wp.startDate || '?') + ' &rarr; ' + esc(wp.dueDate || '?');
        var hrs = hoursOf(wp.estimatedTime);
        backdrop = document.createElement('div');
        backdrop.className = 'tpl-backdrop';
        backdrop.addEventListener('click', closePanel);
        panel = document.createElement('div');
        panel.className = 'tpl-panel';
        panel.innerHTML =
          '<div class="tpl-panel-head">' +
            '<span class="tpl-panel-id">' + esc(linkTitle(wp, 'type')) + ' #' + esc(wp.id) + '</span>' +
            '<button type="button" class="tpl-panel-close" title="Close">&times;</button></div>' +
          '<h2 class="tpl-panel-subject">' + esc(wp.subject) + '</h2>' +
          '<div class="tpl-panel-meta">' +
            metaRow('Project', linkTitle(wp, 'project')) +
            metaRow('Status', linkTitle(wp, 'status')) +
            metaRow('Assignee', linkTitle(wp, 'assignee')) +
            metaRow('Priority', linkTitle(wp, 'priority')) +
            '<div class="k">Dates</div><div class="v">' + dates + '</div>' +
            (hrs ? metaRow('Estimated', hrs + 'h') : '') +
            (wp.percentageDone != null ? metaRow('% done', wp.percentageDone + '%') : '') +
          '</div>' +
          '<div class="tpl-panel-desc">' + ((wp.description && wp.description.html) || '<i>No description</i>') + '</div>' +
          '<a class="button tpl-panel-open" href="/work_packages/' + esc(wp.id) + '">Open full view &rarr;</a>';
        panel.querySelector('.tpl-panel-close').addEventListener('click', closePanel);
        document.body.appendChild(backdrop);
        document.body.appendChild(panel);
        requestAnimationFrame(function () { panel.classList.add('open'); });
      }
      document.addEventListener('keydown', function (e) { if (e.key === 'Escape') closePanel(); });
      document.addEventListener('click', function (e) {
        var a = e.target.closest && e.target.closest('.tpl-card, .tpl-chip');
        if (!a) return;
        if (e.metaKey || e.ctrlKey || e.shiftKey) return;
        e.preventDefault();
        openPanel(a.dataset.wp);
      });

      // Progressive enhancement: replace initials with real avatars where available.
      document.querySelectorAll('.tpl-av[data-uid]').forEach(async function (el) {
        try {
          var r = await fetch('/api/v3/users/' + el.dataset.uid + '/avatar', { credentials: 'same-origin' });
          if (r.ok) {
            var b = await r.blob();
            if (b.size > 0 && b.type.indexOf('image') === 0) {
              el.style.backgroundImage = 'url(' + URL.createObjectURL(b) + ')';
              el.classList.add('has-img');
            }
          }
        } catch (ex) { /* keep initials */ }
      });
    })();
  JS
end
