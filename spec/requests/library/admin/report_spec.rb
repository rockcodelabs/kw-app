# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library inventory report', type: :request do
  let(:user) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory, started_at: 1.hour.ago) }
  let(:page) { Nokogiri::HTML(response.body) }

  before { sign_in user }

  describe 'page' do
    it 'lists every book of a category, not only the first ten' do
      create_list(:library_item, 12, created_at: 1.day.ago)

      get report_admin_inventory_path(inventory)

      missing = page.css('section.library-card').find { |card| card.at_css('h2').text == 'Brakujące' }
      expect(missing.css('li.library-list__item').size).to eq(12)
      expect(page.text).not_to include('Pokazano pierwsze 10')
    end

    it 'lists the found books and links the CSV download' do
      item = create(:library_item, title: 'Znaleziona', created_at: 1.day.ago)
      create(:library_inventory_check, inventory: inventory, item: item)

      get report_admin_inventory_path(inventory)

      found = page.css('section.library-card').find { |card| card.at_css('h2').text == 'Znalezione' }
      expect(found.text).to include('Znaleziona')
      expect(page.at_css("a[href='#{report_admin_inventory_path(inventory, format: :csv)}']").text).to eq('Pobierz CSV')
    end
  end

  describe 'CSV' do
    let(:rows) { CSV.parse(response.body.delete_prefix("\uFEFF"), col_sep: ';') }

    it 'has one row per book and category, with the catalog fields' do
      shelf = create(:library_region, name: 'Bałkany', shelf_number: 4)
      found = create(:library_item, :guide, title: 'Durmitor', original_title: 'Durmitor EN', item_id: 8001, reading_room: true,
                                            countries: %w[Czarnogóra], region_id: shelf.id, created_at: 1.day.ago)
      found.authors << create(:library_author, name: 'Jan Kowalczyk')
      create(:library_inventory_check, inventory: inventory, item: found)
      create(:library_item, title: 'Nie ma', item_id: 8002, created_at: 1.day.ago)

      get report_admin_inventory_path(inventory, format: :csv)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/csv')
      expect(response.body).to start_with("\uFEFF")
      expect(rows.first).to eq(Library::Inventory::ReportCsv::HEADER)
      expect(rows).to include(['Znalezione', '8001', 'Durmitor', 'Durmitor EN', 'Jan Kowalczyk', 'Przewodnik', 'tak',
                               'Czarnogóra', 'Półka 4 · Bałkany'])
      expect(rows).to include(['Brakujące', '8002', 'Nie ma', nil, '', 'Książka', 'nie', '', nil])
    end

    it 'neutralizes cells a spreadsheet would run as a formula' do
      create(:library_item, title: '=HYPERLINK("http://x")', item_id: 8003, created_at: 1.day.ago)

      get report_admin_inventory_path(inventory, format: :csv)

      expect(rows.map { |row| row[2] }).to include(%q('=HYPERLINK("http://x")))
    end

    it 'is forbidden without the library role' do
      sign_in create(:user)

      get report_admin_inventory_path(inventory, format: :csv)

      expect(response).to have_http_status(:forbidden)
    end
  end
end
