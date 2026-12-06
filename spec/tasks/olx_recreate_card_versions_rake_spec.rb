# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'olx:recreate_card_versions rake task' do
  let(:user) { create(:user) }
  let(:announcement) { Olx::SaleAnnouncementRecord.create!(name: 'Czekan', user: user) }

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

  def uploader(original:, card:)
    card_uploader = double('card', file: card.nil? ? nil : stored_file(exists: card))
    double('uploader', file: original.nil? ? nil : stored_file(exists: original), card: card_uploader,
                       recreate_versions!: true)
  end

  before do
    Rails.application.load_tasks unless Rake::Task.task_defined?('olx:recreate_card_versions')
    Rake::Task['olx:recreate_card_versions'].reenable
  end

  def run_task(uploaders)
    allow_any_instance_of(Storage::UploadRecord).to receive(:file) { |record| uploaders.fetch(record.id) }
    expect { Rake::Task['olx:recreate_card_versions'].invoke }.to output.to_stdout
  end

  it 'creates the card version only where the original exists and the card version is missing' do
    needs_card = add_upload
    has_card = add_upload
    no_original = add_upload

    uploaders = {
      needs_card.id => uploader(original: true, card: false),
      has_card.id => uploader(original: true, card: true),
      no_original.id => uploader(original: false, card: false)
    }

    expect(uploaders[needs_card.id]).to receive(:recreate_versions!).with(:card)
    expect(uploaders[has_card.id]).not_to receive(:recreate_versions!)
    expect(uploaders[no_original.id]).not_to receive(:recreate_versions!)

    run_task(uploaders)
  end

  it 'ignores non-image uploads and uploads of other records' do
    pdf = add_upload(content_type: 'application/pdf')
    other = add_upload(uploadable: create(:user))
    uploaders = { pdf.id => uploader(original: true, card: false), other.id => uploader(original: true, card: false) }

    expect(uploaders[pdf.id]).not_to receive(:recreate_versions!)
    expect(uploaders[other.id]).not_to receive(:recreate_versions!)

    run_task(uploaders)
  end

  it 'reports a summary and keeps going after a failure' do
    broken = add_upload
    fine = add_upload
    uploaders = {
      broken.id => uploader(original: true, card: false),
      fine.id => uploader(original: true, card: false)
    }
    allow(uploaders[broken.id]).to receive(:recreate_versions!).and_raise(StandardError, 'boom')
    allow_any_instance_of(Storage::UploadRecord).to receive(:file) { |record| uploaders.fetch(record.id) }

    expect { Rake::Task['olx:recreate_card_versions'].invoke }
      .to output(/#{broken.id} FAILED: StandardError: boom.*#{fine.id} created.*1 created, 0 already had it, 0 original missing from storage, 1 failed/m)
      .to_stdout
  end
end
