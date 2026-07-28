OpenProject::Application.routes.draw do
  # The .js route must come before the global route so the literal path wins
  # over format matching.
  get "team_planner_lite.js", to: "team_planner_lite#script"
  get "team_planner_lite", to: "team_planner_lite#global", as: :team_planner_lite_global

  scope "projects/:project_id" do
    get "team_planner_lite", to: "team_planner_lite#index", as: :project_team_planner_lite
  end
end
