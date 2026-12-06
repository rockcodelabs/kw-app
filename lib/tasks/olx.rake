# frozen_string_literal: true

require 'net/http'

namespace :olx do
  # CarrierWave's own recreate_versions! cannot be used here: reading a stored original through the Fog/OpenStack
  # connection returns 0 bytes in production, so the original is downloaded from its public URL instead and only
  # the :card version is stored (the original and the other versions are not touched).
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
      cache_path = nil
      result =
        if !file.file&.exists?
          :missing_original
        elsif file.card.file&.exists?
          :already_present
        else
          response = Net::HTTP.get_response(URI(file.url))
          raise "download failed: HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

          file.cache!(
            CarrierWave::SanitizedFile.new(tempfile: StringIO.new(response.body), filename: upload[:file],
                                           content_type: upload.content_type)
          )
          cache_path = File.dirname(file.path)
          file.card.store!
          :created
        end
      counts[result] += 1
      puts "[#{index}/#{total}] #{upload.id} #{result}"
    rescue StandardError => e
      counts[:failed] += 1
      puts "[#{index}/#{total}] #{upload.id} FAILED: #{e.class}: #{e.message}"
    ensure
      FileUtils.rm_rf(cache_path) if cache_path
    end

    puts "Done (#{total} photos): #{counts[:created]} created, #{counts[:already_present]} already had it, " \
         "#{counts[:missing_original]} original missing from storage, #{counts[:failed]} failed."
  end
end
