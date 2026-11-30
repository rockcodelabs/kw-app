# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Db::User, type: :model do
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
