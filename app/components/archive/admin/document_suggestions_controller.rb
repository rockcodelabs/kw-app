# frozen_string_literal: true

module Archive
  module Admin
    # The "Podpowiedz" button of the document screen: shows the edit form prefilled with the fields guessed from the
    # text OCR read (Archive::Operation::SuggestFromText), the changed fields highlighted. Saves nothing: the form goes
    # to the normal update, so the person confirms or corrects every value.
    class DocumentSuggestionsController < ::Admin::BaseController
      include FailureMessages
      include DocumentFormFields

      FIELDS = DocumentsController::FIELDS
      NO_CHOICES = { contractors: [], members: [] }.freeze

      layout 'archive'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :load_document

      def show
        suggestion_page
      end

      private

      # Both suggestions (this one, from the text, and the AI one of the subclass) end up on the same form.
      def suggestion_page
        return back(failure_message(:trashed)) if @document.trashed?

        result = suggest
        return back(failure_message(result.failure)) if result.failure?
        return back(failure_message(:nothing_found)) if nothing_found?(result.value!)

        show_suggestion(result.value!)
        render :show
      end

      def suggest
        Archive::Operation::SuggestFromText.new.call(document: @document)
      end

      def source
        :text
      end

      def load_document
        @document = Archive::DocumentRecord.preload(:pages, :contractor, :member).find(params[:document_id])
        authorize! :update, @document
      end

      def nothing_found?(suggestion)
        suggestion.values_at(:fields, :contractors, :members).all?(&:empty?)
      end

      def show_suggestion(suggestion)
        @typed = FIELDS.to_h { |name| [name, field_value_with(suggestion[:fields], name)] }
        @suggested = changed_fields(suggestion[:fields])
        @source = source
        @choices = @document.counterparty ? NO_CHOICES : suggestion.slice(:contractors, :members)
        response.headers['Cache-Control'] = 'private, no-store'
      end

      def field_value_with(fields, name)
        fields.fetch(name) { @document.public_send(name) }
      end

      # { field => what it held before (nil when empty) } for the fields the suggestion would change.
      def changed_fields(fields)
        fields.each_with_object({}) do |(name, value), changed|
          next if text_of(name, value) == text_of(name, @document.public_send(name))

          changed[name] = previous_text(name)
        end
      end

      def previous_text(name)
        return @document.kind_label if name == :kind && @document.kind.present?

        text_of(name, @document.public_send(name))
      end

      def text_of(name, value)
        return value&.strftime('%d.%m.%Y') if name == :document_date

        value.to_s.strip.presence
      end

      def back(message)
        redirect_to archive_document_path(@document), status: :see_other, alert: message
      end
    end
  end
end
