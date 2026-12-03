# frozen_string_literal: true

require 'rails_helper'

# The library layout is the only layout that loads Turbo Drive and the library scripts. They are loaded ONCE, in the
# head, so a Turbo visit never re-evaluates them and the Bluetooth printer connection (window.__libraryLabelPrint, see
# app/assets/library_javascripts/library_label_print.js) survives navigation. Views must never contain scripts.
RSpec.describe 'Library layout (Turbo Drive shell)', type: :request do
  let(:librarian) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory) }
  let!(:item) { create(:library_item, item_id: 1234, title: 'Tatry', countries: %w[Polska Słowacja]) }
  let(:page) { Nokogiri::HTML(response.body) }

  before { sign_in librarian }

  def script_sources
    page.css('head script[src]').map { |script| script['src'] }
  end

  def expect_scripts_in_head_exactly_once
    sources = script_sources
    names = %w[library_label_print library_inventory_scans library_turbo]
    assets = names.map { |name| %r{\A/assets/#{name}(-[0-9a-f]+)?\.js} }
    patterns = [%r{\A/vendor/turbo-[\d.]+\.js\z}, %r{\A/vendor/niimbluelib-0\.49\.1\.min\.js\z}] + assets

    patterns.each { |pattern| expect(sources.grep(pattern).size).to eq(1), "#{pattern} not once in #{sources.inspect}" }
  end

  it 'loads turbo, niimbluelib and the three library scripts exactly once, in order, all deferred' do
    get admin_inventory_path(inventory)

    expect(response).to have_http_status(:ok)
    sources = script_sources
    expect(sources.size).to eq(5)
    expect(sources[0]).to match(%r{\A/vendor/turbo-\d+\.\d+\.\d+\.js\z})
    expect(sources[1]).to eq('/vendor/niimbluelib-0.49.1.min.js')
    expect(sources[2]).to match(%r{\A/assets/library_label_print(-[0-9a-f]+)?\.js})
    expect(sources[3]).to match(%r{\A/assets/library_inventory_scans(-[0-9a-f]+)?\.js})
    expect(sources[4]).to match(%r{\A/assets/library_turbo(-[0-9a-f]+)?\.js})
    expect(page.css('head script[src]')).to all(satisfy { |script| script.key?('defer') })
    expect(page.css('body script')).to be_empty
  end

  it 'serves the vendored turbo file that the layout points at' do
    get admin_inventory_path(inventory)
    turbo_path = script_sources.first

    expect(Rails.public_path.join(turbo_path.delete_prefix('/'))).to exist
  end

  it 'marks the body as the library shell' do
    get admin_inventory_path(inventory)

    expect(page.at_css('body').key?('data-library-shell')).to be(true)
  end

  it 'keeps the csrf meta tags Turbo reads for form submissions and disables link prefetching' do
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true # off in the test env, so csrf_meta_tags would render nothing
    get admin_inventory_path(inventory)

    expect(page.at_css('head meta[name="csrf-param"]')).to be_present
    expect(page.at_css('head meta[name="csrf-token"]')['content']).to be_present
    expect(page.at_css('head meta[name="turbo-prefetch"]')['content']).to eq('false')
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  it 'keeps Turbo off for the link that leaves the library area (Katalog)' do
    get admin_inventory_path(inventory)

    katalog = page.at_xpath('//nav//a[normalize-space()="Katalog"]')
    expect(katalog['href']).to eq(biblioteka_path)
    expect(katalog['data-turbo']).to eq('false')
  end

  it 'leaves in-library links to Turbo (brand link has no data-turbo=false)' do
    get admin_inventory_path(inventory)

    brand = page.at_css('a.library-shell__brand')
    expect(brand['href']).to eq(admin_inventories_path)
    expect(brand['data-turbo']).to be_nil
  end

  it 'never loads the legacy application.js' do
    get admin_inventory_path(inventory)

    expect(response.body).not_to include('application.js')
    expect(script_sources.grep(%r{/application[-.]})).to be_empty
  end

  it 'marks flash messages as turbo-temporary so they never end up in a cached snapshot' do
    patch close_admin_inventory_path(inventory)
    follow_redirect!

    flash_nodes = page.css('.library-flash')
    expect(flash_nodes).not_to be_empty
    expect(flash_nodes).to all(satisfy { |node| node.key?('data-turbo-temporary') })
  end

  describe 'library pages (scripts only in the layout head, never in the body)' do
    {
      'working screen' => -> { admin_inventory_path(inventory) },
      'book screen (lookup)' => -> { lookup_admin_inventory_path(inventory, number: 1234, selected_item_id: item.id) },
      'scans manager' => -> { admin_inventory_item_scans_path(inventory, item.id) },
      'report' => -> { report_admin_inventory_path(inventory) }
    }.each do |name, path_proc|
      it "#{name}: has the shell, the scripts once in the head and no script tag in the body" do
        get instance_exec(&path_proc)
        follow_redirect! while response.redirect?

        expect(response).to have_http_status(:ok)
        expect(page.at_css('body').key?('data-library-shell')).to be(true)
        expect_scripts_in_head_exactly_once
        expect(page.css('body script')).to be_empty
        expect(page.css('script').size).to eq(5)
        body_html = page.at_css('body').to_html
        expect(body_html).not_to include('library_label_print', 'library_inventory_scans', 'niimbluelib')
      end
    end

    it 'round start screen (no open round): the same' do
      get admin_inventories_path

      expect(response).to have_http_status(:ok)
      expect(page.at_css('body').key?('data-library-shell')).to be(true)
      expect_scripts_in_head_exactly_once
      expect(page.css('body script')).to be_empty
    end

    it 'a 422 re-render (blank round name) keeps the shell, so Turbo may render it' do
      post admin_inventories_path, params: { inventory: { name: ' ' } }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(page.at_css('body').key?('data-library-shell')).to be(true)
      expect_scripts_in_head_exactly_once
    end
  end
end
