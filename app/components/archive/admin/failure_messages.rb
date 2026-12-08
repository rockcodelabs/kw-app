# frozen_string_literal: true

module Archive
  module Admin
    # Polish messages for the Failure values of the archive operations, shared by the controllers.
    module FailureMessages
      ALLOWED_FILES = 'Dozwolone są zdjęcia (JPG, PNG, WebP lub HEIC) i pliki PDF, do 15 MB każdy.'
      MAX_PAGES = Archive::PageRecord::MAX_PER_DOCUMENT
      NO_CONTRACT_ACCESS = 'Nie ma takiego rozliczenia albo nie masz do niego dostępu'
      MESSAGES = {
        no_files: 'Wybierz zdjęcie lub plik PDF',
        trashed: 'Dokument jest w koszu. Przywróć go, aby go zmieniać.',
        not_found: 'Nie ma takiej strony',
        not_trashed: 'Najpierw przenieś dokument do kosza.',
        pending: 'Strony są jeszcze czytane. Spróbuj za chwilę.',
        no_text: 'Nie ma tekstu do podpowiedzi. Uzupełnij dane ręcznie.',
        nothing_found: 'Nic nie rozpoznano w odczytanym tekście. Uzupełnij dane ręcznie.',
        invalid_direction: 'Nieprawidłowy kierunek',
        invalid_file: 'Nie można dodać tego pliku. %<files>s',
        default: 'Nie udało się zapisać. Spróbuj ponownie.'
      }.freeze

      private

      def failure_message(failure)
        type, detail = failure.is_a?(Array) ? failure : [failure, nil]
        return too_many_pages_message(detail) if type == :too_many_pages

        format(MESSAGES.fetch(type, MESSAGES.fetch(:default)), files: ALLOWED_FILES)
      end

      # "Nie można powiązać: nie ma takiego kontrahenta" from the contract's field errors.
      def invalid_message(errors)
        "Nie można powiązać: #{errors.values.flatten.first}"
      end

      def too_many_pages_message(room)
        base = "Dokument może mieć najwyżej #{MAX_PAGES} stron"
        return "#{base}. Wybierz mniej plików." if room >= MAX_PAGES
        return "#{base}, nie można dodać więcej." if room <= 0

        "#{base}, możesz dodać jeszcze #{room}."
      end
    end
  end
end
