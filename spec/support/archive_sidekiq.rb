# frozen_string_literal: true

require 'sidekiq/testing'

# Requiring sidekiq/testing switches every spec to fake mode; keep the rest of the suite as it was and use fake mode
# (jobs are collected in an array, nothing goes to Redis) only for the archive specs.
Sidekiq::Testing.disable!

ARCHIVE_SIDEKIQ_SPECS = %r{spec/(components/archive|requests/archive|tasks/archive)}

RSpec.configure do |config|
  config.around(:each, file_path: ARCHIVE_SIDEKIQ_SPECS) do |example|
    Sidekiq::Testing.fake! do
      Sidekiq::Worker.clear_all
      example.run
    end
  end
end
