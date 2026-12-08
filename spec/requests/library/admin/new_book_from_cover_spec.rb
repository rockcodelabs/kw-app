# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library new book from a cover photo', type: :request do
  let(:user) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory) }
  let(:image) { fixture_file_upload(Rails.root.join('spec/fixtures/files/library_scan.jpg'), 'image/jpeg') }
  let(:path) { from_cover_admin_inventory_checks_path(inventory) }
  let(:suggest_metadata) { instance_double(Library::Inventory::Operation::SuggestMetadata) }

  before do
    sign_in user
    allow(Library::Inventory::Operation::SuggestMetadata).to receive(:new).and_return(suggest_metadata)
  end

  context 'when the AI suggests data' do
    before do
      allow(suggest_metadata).to receive(:call).and_return(Dry::Monads.Success({ title: 'Mięguszowiecki', year: 1998 }))
    end

    it 'creates the book with the next number, marks it found, keeps the photo as the cover and shows the suggestion' do
      create(:library_item, item_id: 41)

      expect { post path, params: { image: image } }
        .to change(Library::ItemRecord, :count).by(1).and change(Library::InventoryCheckRecord, :count).by(1)

      item = Library::ItemRecord.order(:id).last
      expect(item.item_id).to eq(42)
      expect(item.scans.map(&:kind)).to eq(['cover'])
      expect(response).to have_http_status(:ok)
      html = Nokogiri::HTML(response.body)
      expect(html.at_css('#item_title')['value']).to eq('Mięguszowiecki')
      expect(html.at_css("form[action='#{save_suggestion_admin_inventory_item_scans_path(inventory, item.id)}']")).to be_present
    end
  end

  context 'when the AI fails' do
    before { allow(suggest_metadata).to receive(:call).and_return(Dry::Monads.Failure(:request_failed)) }

    it 'still creates the book with its cover and opens the book screen with a note' do
      expect { post path, params: { image: image } }.to change(Library::ItemRecord, :count).by(1)

      item = Library::ItemRecord.order(:id).last
      expect(response).to redirect_to(lookup_admin_inventory_path(inventory, number: item.item_id, selected_item_id: item.id))
      expect(flash[:alert]).to include('uzupełnij dane ręcznie')
      expect(item.scans.count).to eq(1)
    end
  end

  it 'creates nothing without a photo' do
    expect { post path }.not_to change(Library::ItemRecord, :count)

    expect(response).to redirect_to(admin_inventory_path(inventory, new_item: 1))
    expect(flash[:alert]).to include('zdjęcie')
  end

  it 'leaves nothing behind when the file is not an accepted image' do
    pdf = fixture_file_upload(Rails.root.join('Gemfile'), 'text/plain')
    allow(suggest_metadata).to receive(:call)

    expect { post path, params: { image: pdf } }.not_to change { [Library::ItemRecord.count, Library::InventoryCheckRecord.count] }
  end

  it 'is forbidden without the library role' do
    sign_in create(:user)

    expect { post path, params: { image: image } }.not_to change(Library::ItemRecord, :count)
  end

  it 'is offered on the new book screen' do
    get admin_inventory_path(inventory, new_item: 1)

    html = Nokogiri::HTML(response.body)
    form = html.at_css("form[action='#{path}']")
    expect(form.at_css('input[type=file][capture]')['accept']).to eq('image/*')
    expect(form['enctype']).to eq('multipart/form-data')
  end
end
