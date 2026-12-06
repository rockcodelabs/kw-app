# frozen_string_literal: true

namespace :olx do
  desc 'Generate the :card image version for existing Giełda Klubowa photos (idempotent, safe to re-run)'
  task recreate_card_versions: :environment do
    scope = Storage::UploadRecord
            .where(uploadable_type: 'Olx::SaleAnnouncementRecord')
            .where('content_type LIKE ?', 'image%')
    total = scope.count
    failed = 0

    scope.find_each.with_index(1) do |upload, index|
      upload.file.recreate_versions!(:card)
      puts "[#{index}/#{total}] #{upload.id}"
    rescue StandardError => e
      failed += 1
      puts "[#{index}/#{total}] #{upload.id} FAILED: #{e.class}: #{e.message}"
    end

    puts "Done. #{total - failed} ok, #{failed} failed."
  end
end
