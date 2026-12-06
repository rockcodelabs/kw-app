# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Homepage Giełda Klubowa widget', type: :request do
  let(:member) { create(:user, :with_membership, :with_profile) }

  before do
    allow_any_instance_of(Storage::FileUploader).to receive(:url).and_return('/uploads/photo.jpg')
    sign_in member
  end

  def add_photo(announcement, content_type: 'image/jpeg')
    Storage::UploadRecord.insert_all!(
      [{ uploadable_id: announcement.id, uploadable_type: announcement.class.name,
         file: 'photo.jpg', content_type: content_type, file_size: 1 }]
    )
  end

  def widget
    Nokogiri::HTML(response.body).css('a.sale-thumb')
  end

  it 'links each announcement to its page, with a photo or an icon placeholder' do
    with_photo = Olx::SaleAnnouncementRecord.create!(name: 'Czekan', user: member)
    add_photo(with_photo)
    without_photo = Olx::SaleAnnouncementRecord.create!(name: 'Lina', user: member)

    get '/'

    expect(response).to have_http_status(:ok)
    expect(widget.map { |a| a['href'] }).to contain_exactly(
      olx_sale_announcement_path(with_photo), olx_sale_announcement_path(without_photo)
    )
    expect(widget.map { |a| a.css('img').size }).to contain_exactly(1, 0)
    expect(response.body).not_to include('data:image/png;base64')
  end

  it 'uses the placeholder for a non-image attachment instead of crashing' do
    announcement = Olx::SaleAnnouncementRecord.create!(name: 'Instrukcja', user: member)
    add_photo(announcement, content_type: 'application/pdf')

    get '/'

    expect(response).to have_http_status(:ok)
    expect(widget.first.css('img')).to be_empty
  end

  it 'shows at most 8 announcements, and never archived or expired ones, not even the owner\'s own' do
    9.times { |i| Olx::SaleAnnouncementRecord.create!(name: "Ogłoszenie #{i}", user: member) }
    Olx::SaleAnnouncementRecord.create!(name: 'Stare', user: create(:user), archived: true)
    Olx::SaleAnnouncementRecord.create!(name: 'Moje stare', user: member, archived: true)
    Olx::SaleAnnouncementRecord.create!(name: 'Przeterminowane', user: member).update_columns(expires_at: 1.day.ago)

    get '/'

    expect(widget.size).to eq(8)
    expect(widget.map { |a| a['title'] }).not_to include('Stare', 'Moje stare', 'Przeterminowane')
  end

  it 'shows nothing for the Giełda when only outdated announcements exist' do
    Olx::SaleAnnouncementRecord.create!(name: 'Moje stare', user: member, archived: true)

    get '/'

    expect(widget).to be_empty
  end
end
