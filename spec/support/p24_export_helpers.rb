# frozen_string_literal: true

# Builds a file in the format of the Przelewy24 panel export "Lista transakcji":
# tab separated, three lines (title, generation time, blank) before the header, amounts in grosze.
module P24ExportHelpers
  P24_EXPORT_HEADER = [
    'L.p.', 'ID transakcji', 'Data przyjęcia', 'Data wpłaty', 'Kwota', 'Klient', 'Kraj', 'Miasto', 'Kod pocztowy',
    'Adres', 'E-mail', 'Wynik transakcji', 'Nr paczki', 'Forma płatności', 'Tytuł', 'ID sesji'
  ].freeze

  # rows: array of hashes with :session_id (required) and optional :batch, :amount (grosze), :result,
  # :transaction_id, :paid_at, :title.
  def p24_export(rows, line_break: "\n")
    lines = [
      'Lista transakcji wygenerowana z panelu administracyjnego systemu Przelewy24.pl',
      'Data wygenerowania: 2026-12-07, godzina: 12:06:30',
      '',
      P24_EXPORT_HEADER.join("\t")
    ]
    rows.each_with_index do |row, index|
      lines << [
        index + 1, row.fetch(:transaction_id, "M04047-#{10_000 + index}"), '2026-11-11 19:01',
        row.fetch(:paid_at, '2026-11-11 19:03'), row.fetch(:amount, 90_000), '', 'PL', '', '', '',
        'payer@example.com', row.fetch(:result, 'wykonana'), row.fetch(:batch, '35337844'), 73,
        row.fetch(:title, 'Kurs: Opłata od Jan Kowalski'), row.fetch(:session_id)
      ].join("\t")
    end
    lines.join(line_break) + line_break
  end
end

RSpec.configure do |config|
  config.include P24ExportHelpers
end
