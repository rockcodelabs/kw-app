# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Giełda Klubowa management', type: :request do
  let(:owner) { create(:user, :with_membership, :with_profile) }
  let(:other) { create(:user) }
  let(:announcement) { Olx::SaleAnnouncementRecord.create!(name: 'Czekan', price: 100, user: owner) }

  before do
    allow_any_instance_of(Storage::FileUploader).to receive(:url).and_return('/uploads/photo.jpg')
  end

  describe 'authorization' do
    it 'sends guests away from edit, update and destroy without changing anything' do
      get edit_olx_sale_announcement_path(announcement)
      expect(response).to redirect_to(root_path)

      patch olx_sale_announcement_path(announcement), params: { sale_announcement: { name: 'Hack' } }
      expect(response).to redirect_to(root_path)

      delete olx_sale_announcement_path(announcement)
      expect(response).to redirect_to(root_path)

      expect(announcement.reload.name).to eq('Czekan')
    end

    it 'does not let another user edit, update or delete the announcement' do
      sign_in other

      get edit_olx_sale_announcement_path(announcement)
      expect(response).to have_http_status(:redirect)

      patch olx_sale_announcement_path(announcement), params: { sale_announcement: { name: 'Hack', archived: true } }
      expect(announcement.reload).to have_attributes(name: 'Czekan', archived: false)

      expect { delete olx_sale_announcement_path(announcement) }.not_to change(Olx::SaleAnnouncementRecord, :count)
    end

    it 'does not let a user create an announcement as someone else' do
      sign_in other

      post olx_sale_announcements_path, params: { sale_announcement: { name: 'Mój', user_id: owner.id } }

      expect(Olx::SaleAnnouncementRecord.find_by(name: 'Mój').user).to eq(other)
    end

    it 'lets the owner edit and archive' do
      sign_in owner

      get edit_olx_sale_announcement_path(announcement)
      expect(response).to have_http_status(:ok)

      patch olx_sale_announcement_path(announcement), params: { sale_announcement: { archived: true } }
      expect(announcement.reload).to be_archived
    end

    it 'does not let an admin delete, edit or renew somebody else\'s announcement either' do
      announcement
      sign_in create(:user, :admin)

      expect { delete olx_sale_announcement_path(announcement) }.not_to change(Olx::SaleAnnouncementRecord, :count)

      patch olx_sale_announcement_path(announcement), params: { sale_announcement: { name: 'Admin was here' } }
      expect(announcement.reload.name).to eq('Czekan')

      announcement.update_columns(expires_at: 2.days.ago)
      patch renew_olx_sale_announcement_path(announcement)
      expect(announcement.reload.status).to eq(:expired)
    end
  end

  describe 'destroy' do
    it 'deletes the announcement and returns to the list' do
      sign_in owner
      announcement

      expect { delete olx_sale_announcement_path(announcement) }.to change(Olx::SaleAnnouncementRecord, :count).by(-1)

      expect(response).to redirect_to(olx_sale_announcements_path)
    end
  end

  describe 'show' do
    it 'offers the owner edit, archive and delete, and no contact button' do
      sign_in owner

      get olx_sale_announcement_path(announcement)

      expect(response.body).to include('Edytuj', 'Archiwizuj', 'Usuń ogłoszenie')
      expect(response.body).not_to include('Napisz do ogłaszającego')
    end

    it 'offers an active member a message to the seller through the inbox' do
      sign_in create(:user, :with_membership, :with_profile)

      get olx_sale_announcement_path(announcement)

      expect(response.body).to include('Napisz do ogłaszającego')
      expect(response.body).to include("recipient_id=#{owner.id}")
      expect(response.body).not_to include('Usuń ogłoszenie')
    end

    it 'points a non-active user to the comments instead of messaging' do
      sign_in other

      get olx_sale_announcement_path(announcement)

      expect(response.body).not_to include('Napisz do ogłaszającego')
      expect(response.body).to include('Zadaj pytanie w komentarzu')
    end

    it 'does not offer messaging when the seller is hidden' do
      owner.update!(hide: true)
      sign_in create(:user, :with_membership, :with_profile)

      get olx_sale_announcement_path(announcement)

      expect(response.body).not_to include('Napisz do ogłaszającego')
    end

    it 'asks guests to sign in and never shows the seller phone or email' do
      get olx_sale_announcement_path(announcement)

      expect(response.body).to include('Zaloguj się')
      expect(response.body).not_to include(owner.phone.to_s)
      expect(response.body).not_to include(owner.email)
    end

    it 'shows the first photo large and opens the others in a reveal' do
      2.times do
        Storage::UploadRecord.insert_all!(
          [{ uploadable_id: announcement.id, uploadable_type: announcement.class.name,
             file: 'p.jpg', content_type: 'image/jpeg', file_size: 1 }]
        )
      end

      get olx_sale_announcement_path(announcement)

      expect(response.body).to include('sale-show-main', 'sale-show-thumbs', 'sale-photo-1')
    end
  end

  describe 'validity and renewing' do
    let(:expired) { announcement.tap { |a| a.update_columns(expires_at: 2.days.ago) } }

    it 'shows the expiry date and the days left on a current announcement' do
      announcement.update_columns(expires_at: 10.days.from_now - 1.minute)

      get olx_sale_announcement_path(announcement)

      expect(response.body).to include("Ważne do #{announcement.reload.expires_at.strftime('%d.%m.%Y')} (jeszcze 10 dni)")
    end

    it 'tells everybody an expired announcement is in the archive, and offers no contact' do
      sign_in create(:user, :with_membership, :with_profile)

      get olx_sale_announcement_path(expired)

      expect(response.body).to include('Przeterminowane', 'znajduje się w archiwum')
      expect(response.body).not_to include('Napisz do ogłaszającego')
      expect(response.body).to include('nie można już pisać do ogłaszającego')
    end

    it 'tells apart an announcement archived by the owner' do
      announcement.update!(archived: true)

      get olx_sale_announcement_path(announcement)

      expect(response.body).to include('zarchiwizowane przez ogłaszającego')
    end

    it 'offers the owner "Aktywuj ponownie" for an outdated announcement and "Przedłuż" for a current one' do
      sign_in owner

      get olx_sale_announcement_path(expired)
      expect(response.body).to include('Aktywuj ponownie (na 90 dni)', renew_olx_sale_announcement_path(expired))
      expect(response.body).not_to include('Archiwizuj')

      get olx_sale_announcement_path(announcement.tap { |a| a.update_columns(expires_at: 30.days.from_now) })
      expect(response.body).to include('Przedłuż ważność (90 dni od dziś)', 'Archiwizuj')
    end

    it 'lets the owner renew an expired announcement, which returns to the main list' do
      sign_in owner

      patch renew_olx_sale_announcement_path(expired)

      expect(response).to redirect_to(olx_sale_announcement_path(expired))
      expect(expired.reload.expires_at).to be > 89.days.from_now
      get olx_sale_announcements_path
      expect(response.body).to include('Czekan')
    end

    it 'lets the owner reactivate an archived announcement for another 90 days' do
      announcement.update!(archived: true)
      announcement.update_columns(expires_at: 5.days.ago)
      sign_in owner

      patch renew_olx_sale_announcement_path(announcement)

      expect(announcement.reload).to have_attributes(archived: false, status: :current)
    end

    it 'lets only the owner renew: not another user, an admin or a guest' do
      expired

      patch renew_olx_sale_announcement_path(expired)
      expect(response).to redirect_to(root_path)

      sign_in other
      patch renew_olx_sale_announcement_path(expired)
      expect(expired.reload.status).to eq(:expired)

      sign_in create(:user, :admin)
      patch renew_olx_sale_announcement_path(expired)
      expect(expired.reload.status).to eq(:expired)

      sign_in owner
      patch renew_olx_sale_announcement_path(expired)
      expect(expired.reload.status).to eq(:current)
    end

    it 'shows "Aktywuj ponownie", "Usuń ogłoszenie" and "Edytuj" only to the owner' do
      owner_controls = lambda do
        get olx_sale_announcement_path(expired)
        {
          'Aktywuj ponownie' => response.body.include?(renew_olx_sale_announcement_path(expired)),
          'Usuń ogłoszenie' => response.body.include?('Usuń ogłoszenie'),
          'Edytuj' => response.body.include?(edit_olx_sale_announcement_path(expired))
        }.select { |_, shown| shown }.keys
      end

      expect(owner_controls.call).to be_empty # guest

      sign_in other
      expect(owner_controls.call).to be_empty

      sign_in create(:user, :admin)
      expect(owner_controls.call).to be_empty

      sign_in owner
      expect(owner_controls.call).to eq(['Aktywuj ponownie', 'Usuń ogłoszenie', 'Edytuj'])
    end

    it 'does not extend the validity when the owner only edits the announcement' do
      announcement.update_columns(expires_at: 3.days.from_now)
      sign_in owner

      patch olx_sale_announcement_path(announcement), params: { sale_announcement: { name: 'Nowa nazwa' } }

      expect(announcement.reload.expires_at).to be_within(1.second).of(3.days.from_now)
    end
  end

  describe 'index search and pagination' do
    before do
      Olx::SaleAnnouncementRecord.create!(name: 'Czekan Petzl', price: 300, user: owner)
      Olx::SaleAnnouncementRecord.create!(name: 'Lina Beal', price: 50, user: other)
    end

    it 'filters by the search query' do
      get olx_sale_announcements_path, params: { q: 'czekan' }

      expect(response.body).to include('Czekan Petzl', 'Znaleziono: 1')
      expect(response.body).not_to include('Lina Beal')
    end

    it 'shows a no-results message with a way to clear the filters' do
      get olx_sale_announcements_path, params: { q: 'nieistniejące' }

      expect(response.body).to include('Brak wyników', 'Wyczyść filtry')
    end

    it 'sorts by price' do
      get olx_sale_announcements_path, params: { sort: 'price_asc' }

      expect(response.body.index('Lina Beal')).to be < response.body.index('Czekan Petzl')
    end

    it 'shows only my announcements in each tab when asked' do
      Olx::SaleAnnouncementRecord.create!(name: 'Stary kask', user: owner, archived: true)
      Olx::SaleAnnouncementRecord.create!(name: 'Cudzy kask', user: other, archived: true)
      sign_in owner

      get olx_sale_announcements_path, params: { mine: '1' }
      expect(response.body).to include('Czekan Petzl')
      expect(response.body).not_to include('Lina Beal', 'Stary kask')

      get olx_sale_announcements_path, params: { mine: '1', tab: 'archive' }
      expect(response.body).to include('Stary kask')
      expect(response.body).not_to include('Cudzy kask', 'Czekan Petzl')
    end

    it 'ignores the "mine" filter for guests' do
      get olx_sale_announcements_path, params: { mine: '1' }

      expect(response.body).to include('Czekan Petzl', 'Lina Beal')
    end

    it 'paginates and keeps the query across pages' do
      stub_const('Olx::SaleAnnouncementsController::PER_PAGE', 1)

      get olx_sale_announcements_path, params: { q: 'a', sort: 'price_asc' }

      expect(response.body).to include('page=2')
      expect(response.body).to include('sort=price_asc')
    end
  end
end
