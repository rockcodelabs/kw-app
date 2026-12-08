# frozen_string_literal: true

namespace :library do
  desc 'Copy library_items.autors (place and year) into edition_info. Dry run unless APPLY=1'
  task backfill_edition_info: :environment do
    apply = ENV['APPLY'] == '1'
    result = Library::Operation::BackfillEditionInfo.new.call(apply: apply)

    if result.failure?
      abort "backfill_edition_info FAILED, nothing was changed: #{result.failure.inspect}"
    end

    stats = result.success
    puts "Library items:            #{stats[:total]}"
    puts "With autors:              #{stats[:with_autors]}"
    puts "edition_info already set: #{stats[:already_filled]}"
    puts "To fill (candidates):     #{stats[:candidates]}"
    puts 'Sample:'
    stats[:sample].each { |row| puts "  ##{row[:number]} (id #{row[:id]}) -> #{row[:edition_info].inspect}" }

    if apply
      puts "APPLIED: #{stats[:updated]} rows updated (autors untouched)."
    else
      puts 'DRY RUN: nothing was written. Re-run with APPLY=1 to write.'
    end
  end

  desc 'Create the starting shelves (regions) with their countries. Dry run unless APPLY=1'
  task seed_regions: :environment do
    apply = ENV['APPLY'] == '1'
    result = Library::Regions::Operation::Seed.new.call(apply: apply)

    abort "seed_regions FAILED, nothing was changed: #{result.failure.inspect}" if result.failure?

    stats = result.success
    stats[:shelves].each do |row|
      label = format('%<number>2d. %<name>s', number: row[:number], name: row[:name])
      if row[:action] == :conflict
        puts "#{label}: CONFLICT, shelf number #{row[:number]} belongs to #{row[:clash_with].inspect}, skipped"
        next
      end

      puts "#{label}: #{row[:action]}#{row[:add].any? ? ", countries to add: #{row[:add].join(', ')}" : ''}"
      row[:skipped].each { |country, owner| puts "      skipped #{country} (already on shelf #{owner.inspect})" }
    end

    if apply
      puts "APPLIED: #{stats[:created]} created, #{stats[:completed]} completed, #{stats[:unchanged]} unchanged, #{stats[:conflicts]} conflicts (books untouched)."
    else
      puts "Would create #{stats[:created]}, complete #{stats[:completed]}, leave #{stats[:unchanged]}, skip #{stats[:conflicts]} conflicts."
      puts 'DRY RUN: nothing was written. Re-run with APPLY=1 to write.'
    end
  end

  desc 'Copy the image files of library_items.attachments into scans. Dry run unless APPLY=1'
  task migrate_legacy_images: :environment do
    apply = ENV['APPLY'] == '1'
    result = Library::Operation::MigrateLegacyImages.new.call(apply: apply)

    abort "migrate_legacy_images FAILED, nothing was changed: #{result.failure.inspect}" if result.failure?

    stats = result.success
    stats[:items].each do |row|
      line = "##{row[:number]} (id #{row[:id]}): #{row[:status]}"
      line += ", images #{row[:copy]}" if row[:copy]
      line += ", left over #{row[:left_over]}" if row[:left_over].to_i.positive?
      line += ", other files kept #{row[:other_files]}" if row[:other_files].positive?
      line += " ERROR #{row[:error]}" if row[:error]
      puts line
    end
    puts "Items with attachments: #{stats[:items].size}"
    puts "Already have scans: #{stats[:has_scans]}, no copyable images: #{stats[:no_images]}"
    puts "Images #{apply ? 'copied' : 'to copy'}: #{stats[:images]} (left over, over the limit: #{stats[:left_over]})"
    puts "Failed items: #{stats[:failed]}" if stats[:failed].positive?
    puts(apply ? 'APPLIED (originals in attachments untouched).' : 'DRY RUN: nothing was written. Re-run with APPLY=1 to write.')
  end

  desc 'List library numbers used by more than one book (read only)'
  task duplicate_numbers: :environment do
    items = Library::ItemRecord.duplicated_numbers.order(:item_id, :id)
    puts "Next free number: #{Library::ItemRecord.next_number}"
    items.group_by(&:item_id).each do |number, group|
      puts "##{number}"
      group.each { |item| puts "  id #{item.id}: #{item.title[0, 70]} (#{item.doc_type}, added #{item.created_at.to_date})" }
    end
    puts "#{items.map(&:item_id).uniq.size} duplicated numbers, #{items.size} books."
  end

  desc 'Merge duplicate and misspelled tags, copy country tags into countries. Dry run unless APPLY=1'
  task cleanup_tags: :environment do
    apply = ENV['APPLY'] == '1'
    result = Library::Operation::CleanupTags.new.call(apply: apply)

    abort "cleanup_tags FAILED, nothing was changed: #{result.failure.inspect}" if result.failure?

    plan = result.success
    plan[:renames].each { |row| puts "rename tag #{row[:id]}: #{row[:from].inspect} -> #{row[:to].inspect}" }
    plan[:merges].each do |row|
      puts "merge #{row[:drop].inspect} (id #{row[:drop_id]}) into #{row[:keep].inspect} (id #{row[:keep_id]}): " \
           "#{row[:items_moved]} items moved, #{row[:children_moved]} child tags moved"
    end
    plan[:country_updates].each { |row| puts "country #{row[:country]}: added to #{row[:items]} books" }
    puts(apply ? 'APPLIED.' : 'DRY RUN: nothing was written. Re-run with APPLY=1 to write.')
  end

  desc 'Fill blank catalog fields (type, countries, shelf, guide types, year) from titles and tags. Dry run unless APPLY=1'
  task backfill_catalog: :environment do
    apply = ENV['APPLY'] == '1'
    result = Library::Operation::BackfillCatalog.new.call(apply: apply)

    abort "backfill_catalog FAILED, nothing was changed: #{result.failure.inspect}" if result.failure?

    stats = result.success
    puts "Library items: #{stats[:items]}, with changes: #{stats[:changed]}"
    stats[:by_field].each do |field, count|
      puts "#{field}: #{count}"
      stats[:samples][field].each { |line| puts "    #{line}" }
    end
    puts(apply ? 'APPLIED (only blanks were filled, updated_at untouched).' : 'DRY RUN: nothing was written. Re-run with APPLY=1 to write.')
  end
end
