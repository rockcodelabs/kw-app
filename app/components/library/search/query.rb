# frozen_string_literal: true

module Library
  module Search
    # The member catalog search: free text plus filters, all taken from request params, so the state lives in
    # the URL. Text goes through `ItemRecord.text_search` (pg_search), a bare number jumps to that library number
    # first. Unknown filter values are ignored, never an error.
    #
    #   Library::Search::Query.new(params.permit(...)).call  # => ActiveRecord::Relation
    class Query
      SORTS = %w[relevance newest title year].freeze
      # `type=all` says "every type" on purpose (the member page shows guides when no type is given).
      ALL_TYPES = 'all'

      attr_reader :text, :type, :country, :shelf, :tag, :reading_room, :available, :sort

      def initialize(params = {}, scope: ItemRecord.all)
        params = (params || {}).to_h.with_indifferent_access
        @scope = scope
        @text = params[:q].to_s.squish
        @type = ItemRecord.doc_types.key?(params[:type].to_s) ? params[:type].to_s : nil
        @all_types = params[:type].to_s == ALL_TYPES
        @country = Catalog.countries.include?(params[:country].to_s) ? params[:country].to_s : nil
        @shelf = integer(params[:shelf])
        @tag = integer(params[:tag])
        @reading_room = { '1' => true, '0' => false }[params[:reading_room].to_s]
        @available = params[:available].to_s == '1'
        @sort = SORTS.include?(params[:sort].to_s) ? params[:sort].to_s : nil
      end

      def call
        relation = filtered(@scope)
        relation = search(relation)
        sorted(relation)
      end

      # Filters in use, for the "clear" chips: [[label_key, value]].
      def active_filters
        { type: type || (ALL_TYPES if @all_types), country: country, shelf: shelf, tag: tag,
          reading_room: reading_room.nil? ? nil : (reading_room ? '1' : '0'),
          available: available ? '1' : nil }.compact
      end

      # Every param in effect, to build links that keep the current state (the page is never part of it).
      def to_params
        active_filters.merge(q: (text if text?), sort: sort).compact
      end

      def text?
        text.present?
      end

      # The sort in effect: relevance only makes sense with text.
      def effective_sort
        return sort if sort && (sort != 'relevance' || text?)

        text? ? 'relevance' : 'newest'
      end

      private

      def filtered(relation)
        relation = relation.where(doc_type: type) if type
        relation = relation.with_country(country) if country
        relation = relation.where(region_id: shelf) if shelf
        relation = relation.where(id: ItemTagsRecord.where(tag_id: tag).select(:item_id)) if tag
        relation = relation.where(reading_room: reading_room) unless reading_room.nil?
        relation = relation.where.not(id: lent_out_ids) if available
        relation
      end

      def lent_out_ids
        ItemReservationRecord.where(back_at: nil).select(:item_id)
      end

      def search(relation)
        return relation unless text?

        if text.match?(/\A\d{1,9}\z/)
          numbered = relation.where(item_id: text.to_i)
          return numbered if numbered.exists?
        end
        relation.text_search(text)
      end

      def sorted(relation)
        case effective_sort
        when 'relevance' then relation.order(updated_at: :desc, id: :desc)
        when 'title' then relation.reorder(Arel.sql('lower(library_items.title) ASC'), id: :asc)
        when 'year' then relation.reorder(Arel.sql('library_items.publishment_at DESC NULLS LAST'), id: :desc)
        else relation.reorder(updated_at: :desc, id: :desc)
        end
      end

      def integer(value)
        value.to_s.match?(/\A[1-9]\d{0,9}\z/) ? value.to_i : nil
      end
    end
  end
end
