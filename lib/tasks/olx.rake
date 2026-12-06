# frozen_string_literal: true

namespace :olx do
  desc 'Generate the :card image version for existing Giełda Klubowa photos (idempotent, safe to re-run)'
  task recreate_card_versions: :environment do
    $stdout.sync = true
    scope = Storage::UploadRecord
            .where(uploadable_type: 'Olx::SaleAnnouncementRecord')
            .where('content_type LIKE ?', 'image%')
    total = scope.count
    counts = Hash.new(0)

    scope.find_each.with_index(1) do |upload, index|
      file = upload.file
      result =
        if !file.file&.exists?
          :missing_original
        elsif file.card.file&.exists?
          :already_present
        else
          file.recreate_versions!(:card)
          :created
        end
      counts[result] += 1
      puts "[#{index}/#{total}] #{upload.id} #{result}"
    rescue StandardError => e
      counts[:failed] += 1
      puts "[#{index}/#{total}] #{upload.id} FAILED: #{e.class}: #{e.message}"
    end

    puts "Done (#{total} photos): #{counts[:created]} created, #{counts[:already_present]} already had it, " \
         "#{counts[:missing_original]} original missing from storage, #{counts[:failed]} failed."
  end
end
