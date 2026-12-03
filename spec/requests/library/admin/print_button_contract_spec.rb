# frozen_string_literal: true

require 'rails_helper'

# The print buttons are read by app/assets/library_javascripts/library_label_print.js. The JS only looks at
# `button[data-print-job]` + `data-job` (one job) and `button[data-print-all]` + `data-jobs` (a list), and it
# rejects anything else with "Nieprawidłowe dane etykiety". This spec pins the markup of the book screen (the only
# page that prints) to that contract, so the view and the script cannot drift apart.
RSpec.describe 'Library label print button contract', type: :request do
  let(:librarian) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory) }
  let!(:item) { create(:library_item, item_id: 1234, title: 'Tatry', countries: countries) }
  let(:book_path) { lookup_admin_inventory_path(inventory, number: 1234, selected_item_id: item.id) }
  let(:countries) { [] }
  let(:page) { Nokogiri::HTML(response.body) }
  let(:png_prefix) { admin_inventory_item_label_path(inventory, item.id, format: :png) }

  before { sign_in librarian }

  def valid_job?(job)
    job.is_a?(Hash) && job.keys.sort == %w[mark png title] && job['mark'].nil? &&
      job['png'].is_a?(String) && job['png'].start_with?('/') && job['title'].is_a?(String) && job['title'].present?
  end

  {
    'no country' => [],
    'one country' => %w[Polska],
    'two countries' => %w[Polska Słowacja]
  }.each do |name, country_list|
    context "with #{name}" do
      let(:countries) { country_list }

      it 'gives every single-job button a valid data-job JSON object' do
        get book_path
        buttons = page.css('button[data-print-job]')

        expect(buttons.size).to eq(country_list.size == 1 ? 2 : 1)
        buttons.each do |button|
          expect(button['type']).to eq('button')
          expect(button['data-job']).to be_present
          expect(valid_job?(JSON.parse(button['data-job']))).to be(true), "invalid job in #{button.text.strip}"
        end
      end

      it 'gives every batch button a valid data-jobs array and no stray single-job data' do
        get book_path
        buttons = page.css('button[data-print-all]')

        expect(buttons.size).to eq(country_list.size > 1 ? 1 : 0)
        buttons.each do |button|
          jobs = JSON.parse(button['data-jobs'])
          expect(jobs).to be_a(Array).and(have_attributes(size: country_list.size))
          expect(jobs).to all(satisfy { |job| valid_job?(job) })
          expect(button['data-job']).to be_nil
        end
      end

      it 'never puts the JSON into the marker attribute the script treats as a flag' do
        get book_path

        page.css('[data-print-job], [data-print-all]').each do |node|
          marker = node['data-print-job'] || node['data-print-all']
          expect(marker).not_to start_with('{', '[')
        end
      end

      it 'only points jobs at label PNGs of this item, with mark always null' do
        get book_path
        jobs = page.css('button[data-print-job]').map { |button| JSON.parse(button['data-job']) } +
               page.css('button[data-print-all]').flat_map { |button| JSON.parse(button['data-jobs']) }

        expect(jobs).not_to be_empty
        jobs.each do |job|
          expect(job['png']).to start_with(png_prefix)
          expect(job['mark']).to be_nil
        end
      end

      it 'has no script tags in the page body (the layout loads the scripts)' do
        get book_path

        expect(page.css('body script')).to be_empty
        body = page.at_css('body').to_html
        expect(body).not_to include('library_label_print', 'niimbluelib', 'library_inventory_scans')
      end

      it 'keeps the printer container, status line, hint and flip checkbox the script needs' do
        get book_path
        container = page.at_css('[data-label-printer]')

        expect(container.at_css('p[data-printer-status][role="status"][aria-live="polite"]')).to be_present
        expect(container.at_css('p[data-printer-unsupported][hidden]')).to be_present
        expect(container.at_css('label > input[type="checkbox"][data-printer-flip]')).to be_present
        expect(container.css('button[data-print-job], button[data-print-all]')).to be_present
      end
    end
  end

  it 'has no script tags on the scans page either' do
    get admin_inventory_item_scans_path(inventory, item.id)

    expect(Nokogiri::HTML(response.body).css('body script')).to be_empty
  end
end
