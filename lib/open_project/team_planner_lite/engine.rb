require "open_project/plugins"

module OpenProject
  module TeamPlannerLite
    class Engine < ::Rails::Engine
      engine_name :openproject_team_planner_lite

      include OpenProject::Plugins::ActsAsOpEngine

      register "openproject-team_planner_lite",
               author_url: "https://github.com/adebnar",
               requires: ">= 14.0.0" do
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

        # Cross-project workload board (global sidebar). Data is scoped to
        # projects/work packages visible to the current user.
        menu :global_menu,
             :team_planner_lite_global,
             { controller: "/team_planner_lite", action: "global" },
             caption: "Team planner (lite)",
             icon: "calendar",
             skip_permissions_check: true
      end
    end
  end
end
