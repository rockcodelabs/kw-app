# frozen_string_literal: true

namespace :archive do
  desc 'Queue the reading of archive pages that are still waiting for it (after a queue outage or a restart)'
  task requeue_ocr: :environment do
    pending = Archive::PageRecord.ocr_pending.where(created_at: ...15.minutes.ago)
    count = 0
    pending.find_each do |page|
      Archive::Workers::ExtractPageTextWorker.perform_async(page.id, 0)
      count += 1
    end
    puts "Queued #{count} #{count == 1 ? 'page' : 'pages'}"
  end
end
