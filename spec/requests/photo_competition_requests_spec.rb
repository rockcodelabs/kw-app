# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Photo competition entries', type: :request do
  before do
    allow_any_instance_of(PhotoCompetition::FileUploader).to receive(:url).and_return('/photo_competitions/photo.jpg')
  end

  it 'shows the photo details without a voting button to a signed-out visitor' do
    photo = create(:photo_competition_request)

    get edition_request_path(edition_id: photo.edition.code, id: photo.id)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(photo.title)
    expect(response.body).not_to include('Polub!')
  end
end
