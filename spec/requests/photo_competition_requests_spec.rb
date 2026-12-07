# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Photo competition entries', type: :request do
  before do
    allow_any_instance_of(PhotoCompetition::FileUploader).to receive(:url).and_return('/photo_competitions/photo.jpg')
    allow_any_instance_of(CarrierWave::Storage::Fog::File).to receive(:url).and_return('/photo_competitions/photo.jpg')
  end

  it 'shows the photo details without a voting button to a signed-out visitor' do
    photo = create(:photo_competition_request)

    get edition_request_path(edition_id: photo.edition.code, id: photo.id)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(photo.title)
    expect(response.body).not_to include('Polub!')
  end

  describe 'changing the category' do
    let(:owner) { create(:user, :with_membership, :with_profile) }
    let(:edition) { create(:photo_competition_edition) }
    let!(:category_a) { create(:photo_competition_category, edition: edition, name: 'Kat. A') }
    let(:category_b) { create(:photo_competition_category, edition: edition, name: 'Kat. B') }
    let!(:photo) { create(:photo_competition_request, edition: edition, category: category_b, user: owner, accepted: false) }

    def update_category(category_id, record: photo)
      patch edition_request_path(edition_id: edition.code, id: record.id), params: { request: { category_record_id: category_id } }
    end

    context 'when signed in as the owner' do
      before { sign_in owner }

      it 'shows the edit form with a link from the upload page' do
        get new_edition_request_path(edition_id: edition.code)
        expect(response.body).to include(edit_edition_request_path(edition_id: edition.code, id: photo.id))

        get edit_edition_request_path(edition_id: edition.code, id: photo.id)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Kat. A')
      end

      it 'moves a not accepted photo to another category' do
        update_category(category_a.id)

        expect(response).to redirect_to(new_edition_request_path(edition_id: edition.code))
        expect(photo.reload.category).to eq(category_a)
      end

      it 'does not change anything else' do
        expect { update_category(category_a.id) }.not_to(change { photo.reload.slice(:title, :accepted, :user_id) })
      end

      it 'refuses to change an accepted photo' do
        photo.update_column(:accepted, true)

        update_category(category_a.id)

        expect(response).to redirect_to(new_edition_request_path(edition_id: edition.code))
        expect(photo.reload.category).to eq(category_b)
      end

      it 'refuses when the edition is closed' do
        edition.update!(closed: true)

        update_category(category_a.id)

        expect(photo.reload.category).to eq(category_b)
      end

      it 'refuses a category of another edition' do
        update_category(create(:photo_competition_category).id)

        expect(response).to have_http_status(:ok)
        expect(photo.reload.category).to eq(category_b)
      end

      it 'refuses when the target category already has 5 of the user photos' do
        5.times { create(:photo_competition_request, edition: edition, category: category_a, user: owner, accepted: false) }

        update_category(category_a.id)

        expect(photo.reload.category).to eq(category_b)
      end
    end

    it 'does not let another user change the photo' do
      sign_in create(:user, :with_membership, :with_profile)

      update_category(category_a.id)

      expect(photo.reload.category).to eq(category_b)
    end

    it 'redirects a signed-out visitor' do
      update_category(category_a.id)

      expect(response).to redirect_to(root_url)
      expect(photo.reload.category).to eq(category_b)
    end
  end
end
