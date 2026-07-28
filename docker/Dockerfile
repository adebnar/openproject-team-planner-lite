ARG OPENPROJECT_VERSION=17
FROM openproject/openproject:${OPENPROJECT_VERSION}

COPY . /app/vendor/openproject-team_planner_lite
COPY docker/Gemfile.plugins /app/Gemfile.plugins

RUN cd /app && \
    bundle config set --local deployment false && \
    bundle install && \
    bundle config set --local deployment true
