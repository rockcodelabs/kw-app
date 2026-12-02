# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Db::User, type: :model do
  describe 'password length' do
    it 'stores and authenticates a 72-byte ASCII password' do
      password = "#{'a' * 71}b"
      user = create(:user)

      expect(user.reset_password(password, password)).to be(true)
      expect(user.reload.valid_password?(password)).to be(true)
      expect(user.valid_password?('a' * 72)).to be(false)
    end

    it 'rejects a multibyte password exceeding the bcrypt limit with a Polish message' do
      user = build(:user, password: 'ą' * 37, password_confirmation: 'ą' * 37)

      I18n.with_locale(:pl) do
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('jest za długie (maksymalnie 72 bajty)')
      end
    end
  end

  describe 'password links' do
    include ActiveSupport::Testing::TimeHelpers
    let(:user) { create(:user) }

    before { allow(user).to receive(:send_devise_notification) }

    def redeem(token)
      described_class.reset_password_by_token(
        reset_password_token: token, password: 'NewPass123', password_confirmation: 'NewPass123'
      )
    end

    it 'accepts an invitation just before 48 hours and consumes it on use' do
      travel_to(Time.current) do
        token = user.send_initial_password_instructions
        travel(48.hours - 1.second)

        expect(redeem(token).errors).to be_empty
        expect(user.reload.reset_password_token_purpose).to be_nil
        expect(redeem(token).errors[:reset_password_token]).not_to be_empty
      end
    end

    it 'rejects an invitation after 48 hours' do
      travel_to(Time.current) do
        token = user.send_initial_password_instructions
        travel(48.hours + 1.second)

        expect(redeem(token).errors.of_kind?(:reset_password_token, :expired)).to be(true)
      end
    end

    it 'replaces an invitation with an ordinary six-hour reset even from a stale record' do
      travel_to(Time.current) do
        stale_user = described_class.find(user.id)
        allow(stale_user).to receive(:send_devise_notification)
        invitation = user.send_initial_password_instructions
        reset = stale_user.send_reset_password_instructions

        expect(described_class.with_reset_password_token(invitation)).to be_nil
        travel(6.hours - 1.second)
        expect(user.reload.reset_password_period_valid?).to be(true)
        travel(6.hours + 1.second)
        expect(redeem(reset).errors.of_kind?(:reset_password_token, :expired)).to be(true)
      end
    end
  end

  describe '#strava_token' do
    it 'persists refreshed credentials and returns the new access token on the first call' do
      user = create(:user, strava_client_id: 'test-client', strava_client_secret: 'test-secret',
                           strava_access_token: 'expired', strava_refresh_token: 'old-refresh',
                           strava_expires_at: 1.hour.ago)
      expires_at = 1.hour.from_now.change(usec: 0)
      client = instance_double(Strava::OAuth::Client)
      response = double(access_token: 'fresh', refresh_token: 'new-refresh', expires_at: expires_at)
      allow(Strava::OAuth::Client).to receive(:new).and_return(client)
      allow(client).to receive(:oauth_token)
        .with(refresh_token: 'old-refresh', grant_type: 'refresh_token')
        .and_return(response)

      expect(user.strava_token).to eq('fresh')
      expect(user.reload).to have_attributes(strava_access_token: 'fresh', strava_refresh_token: 'new-refresh',
                                             strava_expires_at: expires_at)
    end
  end
end
