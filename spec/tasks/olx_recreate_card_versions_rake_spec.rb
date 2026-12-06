# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'olx:recreate_card_versions rake task' do
  let(:user) { create(:user) }
  let(:announcement) { Olx::SaleAnnouncementRecord.create!(name: 'Czekan', user: user) }
  let(:url) { 'https://storage.example/original.jpg' }

  def add_upload(uploadable: announcement, content_type: 'image/jpeg')
    Storage::UploadRecord.insert_all!(
      [{ uploadable_id: uploadable.id, uploadable_type: uploadable.class.name,
         file: 'p.jpg', content_type: content_type, file_size: 1 }]
    )
    Storage::UploadRecord.order(:id).last
  end

  def stored_file(exists:)
    instance_double(CarrierWave::Storage::Fog::File, exists?: exists)
  end

  def uploader(original:, card:, cache_path: '/nonexistent/cache/dir/p.jpg')
    card_uploader = double('card', file: card.nil? ? nil : stored_file(exists: card), store!: true)
    double('uploader', file: original.nil? ? nil : stored_file(exists: original), card: card_uploader,
                       url: url, cache!: true, path: cache_path)
  end

  before do
    Rails.application.load_tasks unless Rake::Task.task_defined?('olx:recreate_card_versions')
    Rake::Task['olx:recreate_card_versions'].reenable
    stub_request(:get, url).to_return(status: 200, body: 'jpeg-bytes')
  end

  def run_task(uploaders)
    allow_any_instance_of(Storage::UploadRecord).to receive(:file) { |record| uploaders.fetch(record.id) }
    expect { Rake::Task['olx:recreate_card_versions'].invoke }.to output.to_stdout
  end

  it 'downloads the original and stores only the card version where it is missing' do
    needs_card = add_upload
    has_card = add_upload
    no_original = add_upload

    uploaders = {
      needs_card.id => uploader(original: true, card: false),
      has_card.id => uploader(original: true, card: true),
      no_original.id => uploader(original: false, card: false)
    }

    expect(uploaders[needs_card.id]).to receive(:cache!).with(an_instance_of(CarrierWave::SanitizedFile))
    expect(uploaders[needs_card.id].card).to receive(:store!)
    expect(uploaders[has_card.id]).not_to receive(:cache!)
    expect(uploaders[no_original.id]).not_to receive(:cache!)

    run_task(uploaders)

    expect(a_request(:get, url)).to have_been_made.once
  end

  it 'removes the local cache directory after each photo, also when storing fails' do
    ok = add_upload
    failing = add_upload
    dirs = { ok.id => Dir.mktmpdir, failing.id => Dir.mktmpdir }
    uploaders = {
      ok.id => uploader(original: true, card: false, cache_path: File.join(dirs[ok.id], 'p.jpg')),
      failing.id => uploader(original: true, card: false, cache_path: File.join(dirs[failing.id], 'p.jpg'))
    }
    allow(uploaders[failing.id].card).to receive(:store!).and_raise(StandardError, 'bucket down')

    run_task(uploaders)

    expect(dirs.values.map { |dir| Dir.exist?(dir) }).to eq([false, false])
  end

  # The doubles above cannot notice a call to a non-public CarrierWave method (the first production run did).
  it 'only uses the public API of the real uploader and can clean its cache' do
    png = Base64.decode64('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==')
    real = Storage::UploadRecord.new(content_type: 'image/png', uploadable_type: 'Olx::SaleAnnouncementRecord',
                                     uploadable_id: 1).file

    real.cache!(CarrierWave::SanitizedFile.new(tempfile: StringIO.new(png), filename: 'p.png', content_type: 'image/png'))
    cache_path = File.dirname(real.path)

    expect(real.card).to respond_to(:store!)
    expect(Dir.exist?(cache_path)).to be(true)
    FileUtils.rm_rf(cache_path)
    expect(Dir.exist?(cache_path)).to be(false)
  end

  it 'ignores non-image uploads and uploads of other records' do
    pdf = add_upload(content_type: 'application/pdf')
    other = add_upload(uploadable: create(:user))
    uploaders = { pdf.id => uploader(original: true, card: false), other.id => uploader(original: true, card: false) }

    expect(uploaders[pdf.id].card).not_to receive(:store!)
    expect(uploaders[other.id].card).not_to receive(:store!)

    run_task(uploaders)
  end

  it 'reports a failed download, keeps going, and prints a summary' do
    broken = add_upload
    fine = add_upload
    uploaders = {
      broken.id => uploader(original: true, card: false),
      fine.id => uploader(original: true, card: false)
    }
    allow(uploaders[broken.id]).to receive(:url).and_return('https://storage.example/gone.jpg')
    stub_request(:get, 'https://storage.example/gone.jpg').to_return(status: 404)
    allow_any_instance_of(Storage::UploadRecord).to receive(:file) { |record| uploaders.fetch(record.id) }

    expect { Rake::Task['olx:recreate_card_versions'].invoke }
      .to output(/#{broken.id} FAILED: RuntimeError: download failed: HTTP 404.*#{fine.id} created.*1 created, 0 already had it, 0 original missing from storage, 1 failed/m)
      .to_stdout
  end
end
