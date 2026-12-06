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
end
