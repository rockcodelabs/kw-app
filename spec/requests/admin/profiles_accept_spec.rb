# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin accepts a candidate', type: :request do
  after { Timecop.return }

  let(:admin) { create(:user, :admin) }
  let!(:profile) do
    create(
      :profile, user: nil, accepted: false, position: ['candidate'], first_name: 'Albert', last_name: 'Ratajczak',
                email: 'albert@example.com', gender: 'male', cost: 125, fee_year: fee_year
    )
  end
  let(:fee_year) { nil }
  let(:kw_id) { 3887 }

  before do
    create(:payment, :prepaid, payable: profile)
    sign_in(admin)
  end

  def accept(params = {})
    put accept_admin_profile_path(profile.id),
        params: { profile: { kw_id: kw_id, application_date: '2026-12-07' }.merge(params) }
  end

  context 'on 7.12.2026, after the candidate paid 50 + 75 zl in the reduced fee window' do
    before { Timecop.freeze('2026-12-07 18:00'.to_time) }

    it 'creates the fee for the current year with the amount that was actually paid' do
      accept

      fee = Db::Membership::Fee.find_by!(kw_id: kw_id)
      expect(fee.year).to eq('2026')
      expect(fee.cost).to eq(125)
      expect(fee.payment).to be_paid
      expect(profile.reload.fee_year).to eq(2026)
      expect(profile).to be_accepted
    end

    it 'keeps the paid amount when the admin moves the fee to the next year' do
      accept(fee_year: 2027)

      fee = Db::Membership::Fee.find_by!(kw_id: kw_id)
      expect(fee.year).to eq('2027')
      expect(fee.cost).to eq(125)
      expect(profile.reload.fee_year).to eq(2027)
    end

    context 'when the candidate chose the next year in the application' do
      let(:fee_year) { 2027 }

      it 'uses the chosen year' do
        accept

        expect(Db::Membership::Fee.find_by!(kw_id: kw_id).year).to eq('2027')
      end
    end

    it 'does not call the new member fee a reactivation' do
      accept

      expect(Db::Membership::Fee.find_by!(kw_id: kw_id).description).not_to include('reaktywacyjna')
    end
  end
end
