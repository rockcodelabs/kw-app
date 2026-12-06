# frozen_string_literal: true

module Library
  module Inventory
    class SuggestionContract < Dry::Validation::Contract
      option :tag_ids
      # Names of the shelves (regions) the model may choose from; with none, only null is accepted.
      option :region_names, default: -> { [] }

      config.validate_keys = true

      json do
        required(:title).maybe(:string)
        required(:original_title).maybe(:string)
        required(:publisher).maybe(:string)
        required(:edition_info).maybe(:string)
        required(:doc_type).maybe(:string)
        required(:region).maybe(:string)
        required(:description).maybe(:string)
        required(:notes).maybe(:string)
        required(:year).maybe(:integer)
        required(:authors).array(:string)
        required(:disciplines).array(:string)
        required(:countries).array(:string)
        required(:tag_ids).array(:integer)
      end

      rule(:doc_type) do
        key.failure('is not a valid document type') unless value.nil? || ItemRecord.doc_types.key?(value)
      end

      rule(:disciplines) do
        key.failure('contains unknown disciplines') unless (value - Catalog::DISCIPLINES).empty?
      end

      rule(:countries) do
        key.failure('contains unknown countries') unless (value - Catalog::COUNTRIES).empty?
      end

      rule(:tag_ids) do
        key.failure('contains unknown tag IDs') unless (value - tag_ids).empty?
      end

      rule(:region) do
        key.failure('is not a known region') unless value.nil? || region_names.include?(value)
      end
    end
  end
end
