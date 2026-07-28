require_relative "lib/open_project/team_planner_lite/version"

Gem::Specification.new do |s|
  s.name        = "openproject-team_planner_lite"
  s.version     = OpenProject::TeamPlannerLite::VERSION
  s.authors     = ["Andrew Debnar"]
  s.summary     = "Lightweight team planner board for OpenProject Community Edition"
  s.description = "A per-member scheduling board for OpenProject CE: project-level and " \
                  "cross-project workload views with drag-to-reassign. A clean-room, " \
                  "community-edition alternative to the Enterprise team planner."
  s.homepage    = "https://github.com/adebnar/openproject-team-planner-lite"
  s.license     = "GPL-3.0"

  s.files = Dir["{app,config,lib}/**/*", "README.md", "LICENSE"]
  s.required_ruby_version = ">= 3.2"
end
