# frozen_string_literal: true

require 'rails_helper'

# Turbo Drive (loaded by the library layout) rejects a non-GET form whose response is a plain 200 with
# "Form responses must redirect to another location". The AI suggestion forms answer a POST with a rendered
# preview (200 or 422) and cannot redirect, because a redirect would need a second paid OpenAI call, so they must
# opt out of Turbo and do an ordinary full page POST.
RSpec.describe 'Library Turbo compatibility', type: :request do
  let(:librarian) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory) }
  let(:item) { create(:library_item, item_id: 4321) }

  before do
    sign_in librarian
    create(:library_scan, :cover, item: item)
  end

  def suggestion_forms(path)
    get path
    Nokogiri::HTML(response.body).css('form').select { |form| form['action'].to_s.end_with?('/scans/suggest') }
  end

  it 'opts the AI suggestion form out of Turbo on the book screen' do
    forms = suggestion_forms(lookup_admin_inventory_path(inventory, number: item.item_id, selected_item_id: item.id))

    # The photo form and the title form ("Podpowiedz z tytułu"); both render a page, so both opt out.
    expect(forms.size).to eq(2)
    expect(forms.map { |form| form['data-turbo'] }).to all(eq('false'))
  end

  it 'opts the AI suggestion form out of Turbo in the photo manager' do
    forms = suggestion_forms(admin_inventory_item_scans_path(inventory, item.id))

    expect(forms.size).to eq(1)
    expect(forms.first['data-turbo']).to eq('false')
  end

  it 'does not cache pages, so history-back never shows stale inventory counters' do
    get admin_inventory_path(inventory)

    expect(Nokogiri::HTML(response.body).at_css('meta[name="turbo-cache-control"]')['content']).to eq('no-cache')
  end

  it 'makes every other non-GET form on the book screen end in a redirect-friendly action' do
    get lookup_admin_inventory_path(inventory, number: item.item_id, selected_item_id: item.id)
    forms = Nokogiri::HTML(response.body).css('form').reject { |form| form['data-turbo'] == 'false' }

    forms.each do |form|
      method = (form.at_css('input[name="_method"]')&.[]('value') || form['method']).to_s.downcase
      next if method == 'get'

      expect(form['action']).not_to end_with('/scans/suggest')
    end
  end
end
