# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Training::Activities::Workers::SyncStravaActivityWorker do
  subject(:worker) { described_class.new }

  let(:user) { build_stubbed(:user) }
  let(:fetcher) { instance_double(Training::Activities::StravaFetcher) }
  let(:strava_id) { 123 }
  let(:error) { Strava::Errors::Fault.new(status: status, body: { 'message' => message }) }

  before do
    allow(Db::User).to receive(:find).with(user.id).and_return(user)
    allow(worker).to receive(:strava_fetcher).and_return(fetcher)
    allow(fetcher).to receive(:activity).with(user: user, strava_id: strava_id).and_raise(error)
  end

  context 'when Strava denies access' do
    let(:status) { 403 }
    let(:message) { 'Forbidden' }

    it 'skips the import without raising a retryable exception' do
      expect(user).not_to receive(:mountain_routes)
      expect(worker.perform(user.id, strava_id, nil)).to be(false)
    end
  end

  context 'when Strava has a server error' do
    let(:status) { 503 }
    let(:message) { 'Service Unavailable' }

    it 'lets Sidekiq retry the failure' do
      expect { worker.perform(user.id, strava_id, nil) }.to raise_error(Strava::Errors::Fault, message)
    end
  end
end
