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

  it 'shows archived announcements only to their owner, labelled as outdated' do
    Olx::SaleAnnouncementRecord.create!(name: 'Zarchiwizowany plecak', user: owner, archived: true)

    get olx_sale_announcements_path
    expect(response.body).not_to include('Zarchiwizowany plecak')

    sign_in owner
    get olx_sale_announcements_path
    expect(response.body).to include('Zarchiwizowany plecak', 'Nieaktualne', 'is-archived')
  end

  it 'offers the add button only to signed-in users' do
    get olx_sale_announcements_path
    expect(response.body).not_to include('Dodaj ogłoszenie')

    sign_in owner
    get olx_sale_announcements_path
    expect(response.body).to include('Dodaj ogłoszenie')
  end
end
