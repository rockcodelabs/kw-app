# frozen_string_literal: true

require 'rails_helper'

# The print buttons are read by app/assets/library_javascripts/library_label_print.js. The JS only looks at
# `button[data-print-job]` + `data-job` (one job) and `button[data-print-all]` + `data-jobs` (a list), and it
# rejects anything else with "Nieprawidłowe dane etykiety". This spec pins the markup to that contract on every
# page that prints, so the view and the script cannot drift apart again.
RSpec.describe 'Library label print button contract', type: :request do
  let(:librarian) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory) }
  let!(:item) do
    create(:library_item, item_id: 1234, title: 'Tatry', label_status: :needed, flag_needed: true,
                          countries: %w[Polska Słowacja])
  end
  let(:pages) do
    {
      'label page' => -> { admin_inventory_item_label_path(inventory, item.id) },
      'print list' => -> { labels_admin_inventory_path(inventory) }
    }
  end

  before do
    sign_in librarian
    # One label job only, so the print list also renders a single-job button.
    create(:library_item, item_id: 77, title: 'Alpy', label_status: :needed)
  end

  def valid_job?(job)
    return false unless job.is_a?(Hash) && job['png'].is_a?(String) && job['png'].start_with?('/')
    return false unless job['title'].is_a?(String)

    mark = job['mark']
    mark.nil? || (mark['url'].to_s.start_with?('/') && mark['params'].is_a?(Hash) &&
                  %w[label flag].include?(mark['params']['printed']))
  end

  it 'gives every single-job button a data-job JSON object and no stray list' do
    pages.each do |name, path|
      get instance_exec(&path)
      buttons = Nokogiri::HTML(response.body).css('button[data-print-job]')

      expect(buttons).not_to be_empty, "#{name} has no single-job print button"
      buttons.each do |button|
        expect(button['data-job']).to be_present, "#{name}: #{button.text.strip.inspect} has no data-job"
        expect(valid_job?(JSON.parse(button['data-job']))).to be(true), "#{name}: invalid job in #{button.text.strip}"
      end
    end
  end

  it 'gives every batch button a data-jobs JSON array of valid jobs' do
    pages.each do |name, path|
      get instance_exec(&path)
      buttons = Nokogiri::HTML(response.body).css('button[data-print-all]')

      expect(buttons).not_to be_empty, "#{name} has no batch print button"
      buttons.each do |button|
        jobs = JSON.parse(button['data-jobs'])
        expect(jobs).to be_a(Array).and(be_present), "#{name}: #{button.text.strip.inspect} has no jobs"
        expect(jobs).to all(satisfy { |job| valid_job?(job) })
      end
    end
  end

  it 'never puts the JSON into the marker attribute the script treats as a flag' do
    pages.each do |name, path|
      get instance_exec(&path)
      doc = Nokogiri::HTML(response.body)

      doc.css('[data-print-job], [data-print-all]').each do |node|
        marker = node['data-print-job'] || node['data-print-all']
        expect(marker).not_to start_with('{', '['), "#{name}: JSON found in a marker attribute"
      end
    end
  end

  it 'only points jobs at label PNGs and mark URLs of this item on the same origin' do
    get admin_inventory_item_label_path(inventory, item.id)
    jobs = Nokogiri::HTML(response.body).css('button[data-print-job]').map { |b| JSON.parse(b['data-job']) }

    jobs.each do |job|
      expect(job['png']).to start_with(admin_inventory_item_label_path(inventory, item.id, format: :png))
      expect(job['mark']['url']).to eq(admin_inventory_item_label_path(inventory, item.id)) if job['mark']
    end
  end
end
