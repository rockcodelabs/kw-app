# frozen_string_literal: true

module Archive
  # The history page of a document: who did what and when, newest first, built from the PaperTrail versions of the
  # document (its own fields, the trash and the restore; links to settlement contracts and pages are not versioned).
  #
  # `version.changeset` is empty whenever the changes hold a timestamp (the `deleted_at` of the trash, PaperTrail 16
  # loads `object_changes` with a strict YAML loader), so the changes are read here with an explicit list of
  # permitted classes. A version that cannot be read is shown without its changes instead of failing the page.
  class DocumentHistory
    Entry = Struct.new(:at, :who, :title, :changes)
    Change = Struct.new(:label, :from, :to)

    MAX_ENTRIES = 200
    UNKNOWN_USER = 'Nieznany użytkownik'
    DELETED_CONTRACTOR = '(usunięty kontrahent)'
    DELETED_MEMBER = '(usunięty członek)'
    PERMITTED_CLASSES = [Date, Time, Symbol, ActiveSupport::TimeWithZone, ActiveSupport::TimeZone].freeze
    LABELS = {
      'kind' => 'Rodzaj', 'title' => 'Tytuł', 'author' => 'Autor', 'document_date' => 'Data dokumentu',
      'internal_number' => 'Numer w klubie', 'external_number' => 'Numer na dokumencie',
      'counterparty_name' => 'Strona dokumentu', 'contractor_id' => 'Kontrahent', 'user_id' => 'Członek'
    }.freeze

    def initialize(document)
      @document = document
    end

    def entries
      versions = @document.versions.reorder(created_at: :desc, id: :desc).limit(MAX_ENTRIES).to_a
      parsed = versions.map { |version| read_changes(version) }
      lookups = Lookups.new(versions, parsed, @document)
      versions.zip(parsed).map { |version, changes| entry(version, changes, lookups) }
    end

    private

    def read_changes(version)
      changes = YAML.safe_load(version.object_changes.to_s, permitted_classes: PERMITTED_CLASSES, aliases: true)
      changes.is_a?(Hash) ? changes : {}
    rescue Psych::Exception
      {}
    end

    def entry(version, changes, lookups)
      Entry.new(version.created_at, who(version, lookups), title(version, changes), listed(changes, lookups))
    end

    def title(version, changes)
      return 'Dodano dokument' if version.event == 'create'

      trash = changes['deleted_at']
      return 'Zmieniono dane' unless trash.is_a?(Array)

      trash.last.present? ? 'Przeniesiono do kosza' : 'Przywrócono z kosza'
    end

    def who(version, lookups)
      user = lookups.user(version.whodunnit)
      user ||= lookups.creator if version.event == 'create' && version.whodunnit.blank?
      user ? user.display_name : UNKNOWN_USER
    end

    def listed(changes, lookups)
      LABELS.filter_map do |field, label|
        from, to = changes[field]
        next unless changes[field].is_a?(Array)

        Change.new(label, shown(field, from, lookups), shown(field, to, lookups))
      end
    end

    def shown(field, value, lookups)
      return if value.blank?

      case field
      when 'kind' then Archive::DocumentRecord::KIND_LABELS.fetch(kind_name(value), value.to_s)
      when 'document_date' then date_text(value)
      when 'contractor_id', 'user_id' then party_text(field, value, lookups)
      else value.to_s
      end
    end

    def party_text(field, value, lookups)
      return lookups.contractor_name(value) || DELETED_CONTRACTOR if field == 'contractor_id'

      lookups.user(value)&.display_name || DELETED_MEMBER
    end

    def date_text(value)
      value.respond_to?(:strftime) ? value.strftime('%d.%m.%Y') : value.to_s
    end

    def kind_name(value)
      value.is_a?(Integer) ? Archive::DocumentRecord.kinds.key(value) : value.to_s
    end

    # The users and contractors named in the versions, read in one query each.
    class Lookups
      def initialize(versions, parsed, document)
        @document = document
        @users = Db::User.where(id: user_ids(versions, parsed)).index_by(&:id)
        @contractors = Settlement::ContractorRecord.where(id: ids(parsed, 'contractor_id')).index_by(&:id)
      end

      def user(id)
        @users[Integer(id.to_s, 10, exception: false)]
      end

      def contractor_name(id)
        @contractors[Integer(id.to_s, 10, exception: false)]&.name
      end

      def creator
        @document.created_by
      end

      private

      def user_ids(versions, parsed)
        versions.map { |version| version.whodunnit.to_s[/\A\d+\z/] }.compact.map(&:to_i) + ids(parsed, 'user_id')
      end

      def ids(parsed, field)
        parsed.flat_map { |changes| Array(changes[field]) }.compact.grep(Integer)
      end
    end
  end
end
