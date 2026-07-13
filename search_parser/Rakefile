# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"

RSpec::Core::RakeTask.new(:spec)

RSpec::Core::RakeTask.new(:integration) do |t|
  t.rspec_opts = "--tag integration"
end

namespace :integration do
  desc "Start OpenSearch via Docker Compose"
  task :up do
    system "docker compose -f #{File.expand_path("../../docker-compose.yml", __dir__)} up -d"
    puts "Waiting for OpenSearch to be ready..."
    sleep 5
    30.times do
      begin
        require "net/http"
        uri = URI(ENV.fetch("OPENSEARCH_URL", "http://localhost:9200"))
        resp = Net::HTTP.get_response(uri)
        if resp.is_a?(Net::HTTPOK)
          puts "OpenSearch is ready!"
          break
        end
      rescue StandardError
        nil
      end
      sleep 2
    end
  end

  desc "Stop OpenSearch Docker container"
  task :down do
    system "docker compose -f #{File.expand_path("../../docker-compose.yml", __dir__)} down"
  end

  desc "Run integration tests (starts server if needed)"
  task test: :up do
    Rake::Task["integration"].invoke
  end
end

require "standard/rake"

task default: %i[spec standard]
