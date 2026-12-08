# frozen_string_literal: true

module Archive
  # Lets only one page be read at a time (Tesseract), however many Sidekiq threads there are: the production job
  # container is small (640 MB, 1 CPU) and Sidekiq OSS cannot limit one queue to a single thread. A Postgres advisory
  # lock needs no new service and is released by the database if the process dies.
  module OcrLock
    KEY = 4_714_001

    module_function

    # Runs the block while holding the lock and returns true; returns false, without running it, when another
    # connection holds the lock.
    def with
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        return false unless connection.select_value("SELECT pg_try_advisory_lock(#{KEY})")

        begin
          yield
          true
        ensure
          connection.execute("SELECT pg_advisory_unlock(#{KEY})")
        end
      end
    end
  end
end
