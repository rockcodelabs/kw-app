# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Giełda Klubowa index', type: :request do
  let(:owner) { create(:user, first_name: 'Anna', last_name: 'Wspinaczka') }

  def add_photo(announcement, content_type: 'image/jpeg')
    Storage::UploadRecord.insert_all!(
      [{ uploadable_id: announcement.id, uploadable_type: announcement.class.name,
         file: 'photo.jpg', content_type: content_type, file_size: 1 }]
    )
  end

  before do
    allow_any_instance_of(Storage::FileUploader).to receive(:url).and_return('/uploads/photo.jpg')
  end

  it 'shows an empty state when there are no announcements' do
    get olx_sale_announcements_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Brak ogłoszeń')
  end

  it 'renders one card per announcement as a single link with price, title and seller' do
    announcement = Olx::SaleAnnouncementRecord.create!(name: 'Czekan Petzl', price: 250, user: owner)
    add_photo(announcement)

    get olx_sale_announcements_path

    expect(response.body).to include('Czekan Petzl', '250 zł', owner.display_name)
    expect(response.body.scan(%(href="#{olx_sale_announcement_path(announcement)}")).size).to eq(1)
    expect(response.body).not_to include('Brak zdjęcia')
  end

  it 'uses a placeholder and "Cena do uzgodnienia" when there is no photo or price' do
    Olx::SaleAnnouncementRecord.create!(name: 'Lina 60 m', user: owner)

    get olx_sale_announcements_path

    expect(response.body).to include('Brak zdjęcia', 'Cena do uzgodnienia')
  end

  it 'does not treat a non-image attachment as the cover photo' do
    announcement = Olx::SaleAnnouncementRecord.create!(name: 'Karabinki', user: owner)
    add_photo(announcement, content_type: 'application/pdf')

    get olx_sale_announcements_path

    expect(response.body).to include('Brak zdjęcia')
  end

  it 'marks new announcements and does not mark old ones' do
    Olx::SaleAnnouncementRecord.create!(name: 'Nowa uprząż', user: owner)
    Olx::SaleAnnouncementRecord.create!(name: 'Stary kask', user: owner, created_at: 30.days.ago)

    get olx_sale_announcements_path

    expect(response.body.scan('sale-card-badge').size).to eq(1)
  end

  describe 'archive (nieaktualne i przeterminowane)' do
    let!(:current) { Olx::SaleAnnouncementRecord.create!(name: 'Aktualny plecak', user: owner) }
    let!(:archived) { Olx::SaleAnnouncementRecord.create!(name: 'Zarchiwizowany czekan', user: owner, archived: true) }
    let!(:expired) do
      Olx::SaleAnnouncementRecord.create!(name: 'Przeterminowana lina', user: owner).tap { |a| a.update_columns(expires_at: 1.day.ago) }
    end

    it 'keeps outdated announcements off the main list, for guests and for their owner' do
      get olx_sale_announcements_path
      expect(response.body).to include('Aktualny plecak')
      expect(response.body).not_to include('Zarchiwizowany czekan', 'Przeterminowana lina')

      sign_in owner
      get olx_sale_announcements_path
      expect(response.body).not_to include('Zarchiwizowany czekan', 'Przeterminowana lina')
    end

    it 'shows them to everybody in the archive tab, labelled by reason, and not the current ones' do
      get olx_sale_announcements_path, params: { tab: 'archive' }

      expect(response.body).to include('Zarchiwizowany czekan', 'Przeterminowana lina', 'is-archived')
      expect(response.body).to include('Nieaktualne</span>', 'Przeterminowane</span>')
      expect(response.body).not_to include('Aktualny plecak')
    end

    it 'shows both tabs with counts, marks the active one and keeps the search across tabs' do
      get olx_sale_announcements_path, params: { tab: 'archive', q: 'lina', sort: 'price_asc' }

      expect(response.body).to include('Aktualne (0)', 'Nieaktualne i przeterminowane (1)')
      expect(response.body).to match(/<li class="is-active"><a href="[^"]*tab=archive/)
      expect(response.body).to include('q=lina').and include('sort=price_asc')
    end

    it 'searches inside the archive only' do
      get olx_sale_announcements_path, params: { tab: 'archive', q: 'czekan' }

      expect(response.body).to include('Zarchiwizowany czekan', 'Znaleziono: 1')
      expect(response.body).not_to include('Przeterminowana lina')
    end

    it 'treats an unknown tab as the main list' do
      get olx_sale_announcements_path, params: { tab: 'whatever' }

      expect(response.body).to include('Aktualny plecak')
      expect(response.body).not_to include('Przeterminowana lina')
    end

    it 'says when the archive is empty' do
      Olx::SaleAnnouncementRecord.where.not(id: current.id).delete_all

      get olx_sale_announcements_path, params: { tab: 'archive' }

      expect(response.body).to include('Archiwum jest puste')
    end
  end

  it 'offers the add button only to signed-in users' do
    get olx_sale_announcements_path
    expect(response.body).not_to include('Dodaj ogłoszenie')

    sign_in owner
    get olx_sale_announcements_path
    expect(response.body).to include('Dodaj ogłoszenie')
  end
end
