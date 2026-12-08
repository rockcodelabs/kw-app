# frozen_string_literal: true

module Archive
  # Input of an archive document (the fields a person fills in or the scan suggestion proposes), see
  # docs/DOCUMENT_ARCHIVE_PLAN.md. Everything is optional (a document can be saved right after taking photos).
  # `to_h` only returns the known fields, so nothing else (created_by_id, deleted_at...) can be mass-assigned.
  class DocumentContract < Dry::Validation::Contract
    config.messages.load_paths << 'app/components/archive/errors.yml'

    TEXT_LIMIT = 255
    NUMBER_LIMIT = 100
    EARLIEST_DATE = Date.new(1900, 1, 1)

    params do
      optional(:kind).maybe(:string)
      optional(:title).maybe(:string, max_size?: TEXT_LIMIT)
      optional(:author).maybe(:string, max_size?: TEXT_LIMIT)
      optional(:counterparty_name).maybe(:string, max_size?: TEXT_LIMIT)
      optional(:internal_number).maybe(:string, max_size?: NUMBER_LIMIT)
      optional(:external_number).maybe(:string, max_size?: NUMBER_LIMIT)
      optional(:document_date).maybe(:date)
      optional(:contractor_id).maybe(:integer)
      optional(:user_id).maybe(:integer)
    end

    rule(:kind) do
      key.failure(:unknown_kind) if value.present? && !Archive::DocumentRecord.kinds.key?(value)
    end

    rule(:document_date) do
      key.failure(:date_out_of_range) if value && (value < EARLIEST_DATE || value > Date.current + 1.year)
    end

    rule(:contractor_id) do
      key.failure(:unknown_contractor) if value && !Settlement::ContractorRecord.exists?(value)
    end

    rule(:user_id) do
      key.failure(:unknown_member) if value && !Db::User.exists?(value)
    end

    rule(:contractor_id, :user_id) do
      if values[:contractor_id] && values[:user_id]
        base.failure('dokument może być powiązany z kontrahentem albo z członkiem, nie z obojgiem')
      end
    end
  end
end
