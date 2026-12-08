# frozen_string_literal: true

module Archive
  module Admin
    # What the field form of the document screen reads from the controller: the value of each field (as typed after a
    # failed save, or as suggested from the text, else the saved one), its error, and whether it is a suggestion.
    module DocumentFormFields
      extend ActiveSupport::Concern

      included do
        helper_method :field_value, :field_error, :suggested_field?, :previous_field_text, :suggestion_label
      end

      private

      def field_value(name)
        (@typed || {}).fetch(name) { @document.public_send(name) }
      end

      def field_error(name)
        Array((@errors || {})[name]).first
      end

      # Fields changed by a suggestion (Archive::Admin::DocumentSuggestionsController), nothing otherwise.
      def suggested_field?(name)
        (@suggested || {}).key?(name)
      end

      def suggestion_label
        @source == :ai ? 'Podpowiedź AI.' : 'Podpowiedź z odczytanego tekstu.'
      end

      # The text of what the field held before a suggestion changed it, nil when it was empty.
      def previous_field_text(name)
        (@suggested || {})[name].presence
      end
    end
  end
end
