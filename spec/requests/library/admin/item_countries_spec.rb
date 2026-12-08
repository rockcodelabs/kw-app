# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library new country from the book screen', type: :request do
  let(:user) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory) }
  let!(:item) { create(:library_item, countries: %w[Polska]) }
  let(:path) { admin_inventory_item_countries_path(inventory, item.id) }
  let(:book_screen) { lookup_admin_inventory_path(inventory, number: item.item_id, selected_item_id: item.id) }

  before { sign_in user }

  it 'creates the country and puts it on the book' do
    expect { post path, params: { name: 'Wyspy Owcze', code: 'fo' } }.to change(Library::CountryRecord, :count).by(1)

    expect(response).to redirect_to(book_screen)
    expect(item.reload.countries).to eq(['Polska', 'Wyspy Owcze'])
    expect(flash[:notice]).to eq('Dodano kraj: Wyspy Owcze')
  end

  it 'adds an existing country instead of creating it twice' do
    expect { post path, params: { name: 'czechy', code: 'zz' } }.not_to change(Library::CountryRecord, :count)

    expect(item.reload.countries).to eq(%w[Polska Czechy])
  end

  it 'explains an invalid code and changes nothing' do
    expect { post path, params: { name: 'Wyspy Owcze', code: 'FOO' } }.not_to change(Library::CountryRecord, :count)

    expect(response).to redirect_to(book_screen)
    expect(flash[:alert]).to include('dwie litery')
    expect(item.reload.countries).to eq(%w[Polska])
  end

  it 'is forbidden without the library role' do
    sign_in create(:user)

    expect { post path, params: { name: 'Wyspy Owcze', code: 'FO' } }.not_to change(Library::CountryRecord, :count)
    expect(response).to redirect_to(root_path)
  end

  it 'is offered on the book screen and the new country becomes a choice and a printable label' do
    Library::CountryRecord.create!(name: 'Wyspy Owcze', code: 'FO')
    item.update_columns(countries: ['Wyspy Owcze'])

    get book_screen

    html = Nokogiri::HTML(response.body)
    expect(html.at_css("form[action='#{path}'] input[name=name]")).to be_present
    expect(html.at_css("form[action='#{path}'] input[name=code]")['maxlength']).to eq('2')
    expect(html.at_css('[data-job]')).to be_present
    expect(html.text).to include('FO ×')
  end
end
