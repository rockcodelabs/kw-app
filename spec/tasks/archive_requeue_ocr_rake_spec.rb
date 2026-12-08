# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'archive:requeue_ocr rake task' do
  let(:worker) { Archive::Workers::ExtractPageTextWorker }
  let(:document) { create(:archive_document) }

  before do
    Rails.application.load_tasks unless Rake::Task.task_defined?('archive:requeue_ocr')
    Rake::Task['archive:requeue_ocr'].reenable
    document
  end

  def make_page(age:, status: :pending)
    page = create(:archive_page, document: document)
    page.update_columns(created_at: age.ago, ocr_status: Archive::PageRecord.ocr_statuses.fetch(status.to_s))
    page
  end

  def run_task
    worker.clear
    expect { Rake::Task['archive:requeue_ocr'].invoke }.to output(/Queued \d+ pages?/).to_stdout
  end

  it 'queues the pages that have been waiting for a long time' do
    old = make_page(age: 2.hours)

    run_task

    expect(worker.jobs.map { |job| job['args'] }).to eq([[old.id, 0]])
  end

  it 'leaves out pages that were saved just now (their own job is on its way)' do
    make_page(age: 1.minute)

    run_task

    expect(worker.jobs).to be_empty
  end

  it 'leaves out pages that are done, failed or skipped' do
    %i[done failed skipped].each { |status| make_page(age: 3.hours, status: status) }

    run_task

    expect(worker.jobs).to be_empty
  end

  it 'also queues pages of documents in the trash, so restoring one finds its text' do
    trashed_document = create(:archive_document, :trashed)
    page = create(:archive_page, document: trashed_document)
    page.update_columns(created_at: 3.hours.ago)

    run_task

    expect(worker.jobs.map { |job| job['args'].first }).to eq([page.id])
  end

  it 'says how many pages it queued' do
    make_page(age: 2.hours)
    make_page(age: 2.hours)
    worker.clear

    expect { Rake::Task['archive:requeue_ocr'].invoke }.to output(/2 pages/).to_stdout
  end
end
