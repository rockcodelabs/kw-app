# frozen_string_literal: true

module Library
  module Operation
    # Tidies the library tags (see docs/LIBRARY_INVENTORY_PLAN.md, step 19), using the data seen on production:
    #
    # 1. RENAMES fix a spelling (Tenerife -> Teneryfa).
    # 2. Tags with the same name (ignoring case and spaces, e.g. two "Norwegia") are merged.
    # 3. MERGES fold an English or misspelled tag into its Polish one: items get the kept tag, children move
    #    under it, the dropped tag is deleted. Items are never deleted, an item that has both tags keeps one.
    # 4. Tags named like a catalog country add that country to the `countries` of their items. The tag itself is
    #    kept (copy, not move), so the tag pages keep working and nothing is lost.
    #
    # Dry run by default (nothing is written). Written in one transaction. Running it twice changes nothing.
    # Tags that do not exist are skipped, so it is safe on any copy of the data.
    class CleanupTags
      include Dry::Monads[:result]

      RENAMES = { 'Tenerife' => 'Teneryfa' }.freeze
      # kept name => names folded into it
      MERGES = {
        'Francja' => ['France'], 'Brazylia' => ['Brasil'], 'Dolomity' => ['Dolomites'], 'Niemcy' => ['Germany'],
        'Hiszpania' => ['Spain'], 'Szwecja' => ['Sweden'], 'Teneryfa' => ['Tereryfa'],
        'przewodnik' => ['guide'], 'beletrystyka polska' => ['Polish literature']
      }.freeze

      # @return [Dry::Monads::Result] Success(Hash: :renames, :merges, :country_updates, :applied) or Failure(Hash)
      def call(apply: false)
        plan = nil
        ActiveRecord::Base.transaction do
          plan = run
          raise ActiveRecord::Rollback unless apply
        end
        Success(plan.merge(applied: apply))
      rescue ActiveRecord::ActiveRecordError => e
        Failure(error: e.class.name, message: e.message)
      end

      private

      # Always executes the changes (so later steps see them); the caller rolls the transaction back for a dry run.
      def run
        { renames: rename, merges: merge_same_names + merge_listed, country_updates: copy_countries }
      end

      def rename
        RENAMES.filter_map do |from, to|
          tag = tags.find { |candidate| normalize(candidate.name) == normalize(from) }
          next unless tag

          tag.update_columns(name: to)
          { id: tag.id, from: from, to: to }
        end
      end

      def merge_same_names
        TagRecord.all.group_by { |tag| normalize(tag.name) }.values.select { |group| group.size > 1 }.flat_map do |group|
          keep = group.max_by { |tag| [item_count(tag), child_count(tag), tag.parent_id ? 1 : 0, -tag.id] }
          (group - [keep]).map { |drop| fold(keep, drop) }
        end
      end

      def merge_listed
        MERGES.flat_map do |keep_name, drop_names|
          drop_names.filter_map do |drop_name|
            keep = find(keep_name)
            drop = find(drop_name)
            fold(keep, drop) if keep && drop && keep.id != drop.id
          end
        end
      end

      def fold(keep, drop)
        moved = 0
        ItemTagsRecord.where(tag_id: drop.id).find_each do |link|
          if ItemTagsRecord.exists?(tag_id: keep.id, item_id: link.item_id)
            link.delete
          else
            link.update_columns(tag_id: keep.id)
            moved += 1
          end
        end
        children = TagRecord.where(parent_id: drop.id).update_all(parent_id: keep.id)
        drop.delete
        { keep: keep.name.strip, keep_id: keep.id, drop: drop.name.strip, drop_id: drop.id, items_moved: moved, children_moved: children }
      end

      def copy_countries
        Catalog::COUNTRIES.filter_map do |country|
          tag_ids = TagRecord.where('btrim(name) = ?', country).pluck(:id)
          next if tag_ids.empty?

          items = ItemRecord.where(id: ItemTagsRecord.where(tag_id: tag_ids).select(:item_id))
                            .where.not('? = ANY(countries)', country)
          count = items.count
          next if count.zero?

          items.find_each { |item| item.update_columns(countries: sort_countries(item.countries + [country])) }
          { country: country, items: count }
        end
      end

      def sort_countries(names)
        names.uniq.sort_by { |name| Catalog::COUNTRIES.index(name) || Catalog::COUNTRIES.size }
      end

      def tags
        TagRecord.all.to_a
      end

      def find(name)
        TagRecord.where('lower(btrim(name)) = ?', normalize(name)).order(:id).first
      end

      def normalize(name)
        name.to_s.strip.downcase
      end

      def item_count(tag)
        ItemTagsRecord.where(tag_id: tag.id).count
      end

      def child_count(tag)
        TagRecord.where(parent_id: tag.id).count
      end
    end
  end
end
