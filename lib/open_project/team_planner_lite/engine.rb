require "open_project/plugins"

module OpenProject
  module TeamPlannerLite
    class Engine < ::Rails::Engine
      engine_name :openproject_team_planner_lite

      include OpenProject::Plugins::ActsAsOpEngine

      register "openproject-team_planner_lite",
               author_url: "https://github.com/adebnar" do
        logged_in = ->(*) { User.current.logged? || !Setting.login_required? }

        # Project-level board (Project menu, below Work packages).
        # The controller enforces :view_work_packages itself, so the menu
        # entry skips the permission map (custom controllers are not in it).
        menu :project_menu,
             :team_planner_lite,
             { controller: "/team_planner_lite", action: "index" },
             caption: "Team planner (lite)",
             after: :work_packages,
             icon: "calendar",
             skip_permissions_check: true,
             if: ->(project) { project.module_enabled?(:work_package_tracking) }

        # Cross-project workload board — registered in the same places the
        # Enterprise team planner appears: the global sidebar and the
        # modules drawer (top menu). Data is scoped to projects/work
        # packages visible to the current user.
        menu :global_menu,
             :team_planner_lite_global,
             { controller: "/team_planner_lite", action: "global" },
             caption: "Team planner (lite)",
             before: :boards,
             after: :calendar_view,
             icon: "calendar",
             skip_permissions_check: true,
             if: logged_in

        menu :top_menu,
             :team_planner_lite_global,
             { controller: "/team_planner_lite", action: "global" },
             context: :modules,
             caption: "Team planner (lite)",
             before: :boards,
             after: :calendar_view,
             icon: "calendar",
             skip_permissions_check: true,
             if: logged_in
      end
    end
  end
end
