# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Library inventory scans administration', type: :request do
  let(:user) { create(:user, :with_library_role) }
  let(:inventory) { create(:library_inventory) }
  let(:item) { create(:library_item) }
  let(:scans_path) { admin_inventory_item_scans_path(inventory, item.id) }
  let(:image) { fixture_file_upload(Rails.root.join('spec/fixtures/files/library_scan.jpg'), 'image/jpeg') }

  before { sign_in user }

  context 'without the library role' do
    let(:user) { create(:user) }

    it 'forbids viewing the scan manager' do
      get scans_path

      expect(response).to redirect_to(root_path)
    end

    it 'forbids uploading a scan' do
      expect do
        post scans_path, params: { scan: { kind: 'cover', image: image } }
      end.not_to change(Library::ScanRecord, :count)

      expect(response).to redirect_to(root_path)
    end
  end

  context 'when the inventory is closed' do
    let(:inventory) { create(:library_inventory, :closed) }

    it 'redirects the scan manager to the report' do
      get scans_path

      expect(response).to redirect_to(report_admin_inventory_path(inventory))
    end

    it 'redirects an upload to the report without saving it' do
      expect do
        post scans_path, params: { scan: { kind: 'cover', image: image } }
      end.not_to change(Library::ScanRecord, :count)

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(report_admin_inventory_path(inventory))
    end
  end

  describe 'GET scan manager' do
    it 'shows the item and its scan slots' do
      create(:library_scan, :cover, item: item)

      get scans_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(item.title, 'Zdjęcia: 1/5', 'Okładka', '5. Wolne miejsce')
    end
  end

  describe 'POST upload' do
    it 'stores a scan on the item and redirects with 303' do
      expect do
        post scans_path, params: { scan: { kind: 'cover', image: image } }
      end.to change { item.scans.count }.by(1)

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(scans_path)
      scan = item.scans.sole
      expect(scan.kind).to eq('cover')
      expect(scan.image.identifier).to eq('library_scan.jpg')
    end

    it 'returns 422 for an invalid kind without saving a scan' do
      expect do
        post scans_path, params: { scan: { kind: 'invalid', image: image } }
      end.not_to change(Library::ScanRecord, :count)

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'returns 422 for a sixth upload without saving it' do
      5.times { |index| create(:library_scan, item: item, position: index + 1) }

      expect do
        post scans_path, params: { scan: { kind: 'other', image: image } }
      end.not_to change { item.scans.count }

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'scan mutations' do
    let!(:scan) { create(:library_scan, :cover, item: item, position: 1) }
    let(:scan_path) { admin_inventory_item_scan_path(inventory, item.id, scan.id) }
    let(:move_path) { move_admin_inventory_item_scan_path(inventory, item.id, scan.id) }

    it 'replaces the image in place and redirects with 303' do
      replacement = Rack::Test::UploadedFile.new(
        StringIO.new(File.binread(image.path)), 'image/jpeg', original_filename: 'replacement.jpg'
      )

      expect do
        patch scan_path, params: { scan: { image: replacement } }
      end.to change { scan.reload.image.identifier }.from('library_scan.jpg').to('replacement.jpg')

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(scans_path)
      expect(item.scans).to contain_exactly(scan)
      expect(scan.kind).to eq('cover')
      expect(scan.position).to eq(1)
    end

    it 'deletes the scan and redirects with 303' do
      expect { delete scan_path }.to change { item.scans.exists?(scan.id) }.from(true).to(false)

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(scans_path)
    end

    { 'up' => [2, 1], 'down' => [1, 2] }.each do |direction, (original, destination)|
      it "moves the scan #{direction} and redirects with 303" do
        scan.update!(position: original)
        neighbor = create(:library_scan, item: item, position: destination)

        patch move_path, params: { direction: direction }

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(scans_path)
        expect(scan.reload.position).to eq(destination)
        expect(neighbor.reload.position).to eq(original)
      end
    end

    context 'when the scan belongs to another item' do
      let(:other_item) { create(:library_item) }
      let(:scan_path) { admin_inventory_item_scan_path(inventory, other_item.id, scan.id) }
      let(:move_path) { move_admin_inventory_item_scan_path(inventory, other_item.id, scan.id) }

      it 'returns 404 for replacement' do
        expect do
          patch scan_path, params: { scan: { image: image } }
        end.not_to change { scan.reload.attributes }

        expect(response).to have_http_status(:not_found)
      end

      it 'returns 404 for deletion without deleting the scan' do
        expect { delete scan_path }.not_to change { item.scans.exists?(scan.id) }

        expect(response).to have_http_status(:not_found)
      end

      it 'returns 404 for reordering without moving the scan' do
        create(:library_scan, item: item, position: 2)

        expect do
          patch move_path, params: { direction: 'down' }
        end.not_to change { scan.reload.position }

        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
