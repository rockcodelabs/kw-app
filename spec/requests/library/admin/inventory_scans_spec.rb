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
      page = Nokogiri::HTML(response.body)
      expect(page.at_css('label[for="new-scan-image"]').text).to eq('Dodaj zdjęcie')
      expect(page.at_css('#new-scan-image[type="file"][accept="image/*"]')['capture']).to eq('environment')
      expect(page.at_css('#new-scan-image').ancestors('form').first.at_css('input[type="submit"]')['value'])
        .to eq('Zapisz zdjęcie')
    end
  end

  describe 'GET edit (catalog fields without AI)' do
    it 'shows the current values to edit by hand' do
      item.update!(original_title: 'High Tatras', publisher: 'Explo')

      get edit_admin_inventory_item_scans_path(inventory, item.id)

      html = Nokogiri::HTML(response.body)
      expect(response).to have_http_status(:ok)
      expect(html.at_css('h1').text).to eq('Dane książki')
      expect(html.at_css('#item_original_title')['value']).to eq('High Tatras')
      expect(html.at_css('#item_publisher')['value']).to eq('Explo')
      expect(html.text).not_to include('Różni się od bieżącej wartości')
    end

    it 'is linked from the book screen' do
      get lookup_admin_inventory_path(inventory, number: item.item_id)

      expect(response.body).to include(edit_admin_inventory_item_scans_path(inventory, item.id))
    end

    it 'is forbidden without the library role' do
      sign_in create(:user)

      get edit_admin_inventory_item_scans_path(inventory, item.id)

      expect(response).to redirect_to(root_path)
    end
  end

  describe 'catalog metadata suggestions' do
    let(:suggest_path) { suggest_admin_inventory_item_scans_path(inventory, item.id) }
    let(:save_suggestion_path) { save_suggestion_admin_inventory_item_scans_path(inventory, item.id) }
    let(:suggest_metadata) { instance_double(Library::Inventory::Operation::SuggestMetadata) }
    let(:scan) { create(:library_scan, :cover, item: item) }
    let(:edited_fields) { { title: 'Poprawiony tytuł', publisher: 'Poprawione wydawnictwo', year: '2021' } }

    before do
      allow(Library::Inventory::Operation::SuggestMetadata).to receive(:new).and_return(suggest_metadata)
    end

    it 'offers an unchecked scan selection and discloses what is sent to OpenAI' do
      scan
      get scans_path

      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      form = page.at_css("form[action='#{suggest_path}'][method='post']")
      expect(form.css('input[type="checkbox"][name="scan_ids[]"]').map { |input| input['value'] })
        .to eq([scan.id.to_s])
      expect(form.at_css('input[name="scan_ids[]"][checked]')).to be_nil
      expect(form.text).to include('Wybierz zdjęcia do wysłania', 'Przygotuj propozycję z OpenAI')
      expect(page.at_css('#scan-suggestion-disclosure').text).to include(
        'Wybrane zdjęcia zostaną wysłane do OpenAI', 'Dane katalogowe nie zmienią się bez zatwierdzenia.'
      )

    end

    it 'previews the suggestion without writing catalog data' do
      allow(suggest_metadata).to receive(:call).and_return(
        Dry::Monads.Success({ title: 'Sugerowany tytuł', year: 1998 })
      )

      expect do
        post suggest_path, params: { scan_ids: [scan.id.to_s] }
      end.not_to change { item.reload.attributes }

      expect(suggest_metadata).to have_received(:call).with(item: item, scan_ids: [scan.id.to_s]).once
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Propozycja danych katalogowych', 'Różni się od bieżącej wartości')
      form = Nokogiri::HTML(response.body).at_css("form[action='#{save_suggestion_path}']")
      expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
      expect(form.at_css('input[name="item[title]"]')['value']).to eq('Sugerowany tytuł')
      expect(form.at_css('input[name="item[year]"]')['value']).to eq('1998')
      back = Nokogiri::HTML(response.body).at_xpath('//a[normalize-space()="Wróć do książki"]')
      expect(back['href']).to eq(
        lookup_admin_inventory_path(inventory, number: item.item_id, selected_item_id: item.id)
      )
    end

    it 'returns 422 on timeout without writing and leaves a manual editing form' do
      allow(suggest_metadata).to receive(:call).and_return(Dry::Monads.Failure(:timeout))

      expect do
        post suggest_path, params: { scan_ids: [scan.id.to_s] }
      end.not_to change { item.reload.attributes }

      expect(response).to have_http_status(:unprocessable_entity)
      page = Nokogiri::HTML(response.body)
      expect(page.at_css('[role="alert"]').text).not_to be_blank
      form = page.at_css("form[action='#{save_suggestion_path}']")
      expect(form.at_css('input[name="item[title]"]')['value']).to eq(item.title)
      expect(form.at_css('input[type="submit"]')['value']).to eq('Zapisz dane katalogowe')
    end

    it 'saves the explicitly edited catalog fields and redirects with 303' do
      patch save_suggestion_path, params: { item: edited_fields }

      expect(response).to have_http_status(:see_other)
      expect(item.reload).to have_attributes(title: edited_fields[:title], publisher: edited_fields[:publisher])
      expect(item.publishment_at.year).to eq(2021)
    end

    it 'returns 422 for invalid edits without writing any submitted fields' do
      expect do
        patch save_suggestion_path, params: { item: edited_fields.merge(title: '') }
      end.not_to change { item.reload.attributes }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include('Nie udało się zapisać danych')
      form = Nokogiri::HTML(response.body).at_css("form[action='#{save_suggestion_path}']")
      expect(form.at_css('input[name="item[publisher]"]')['value']).to eq(edited_fields[:publisher])
    end

    it 'keeps the existing date and rolls back tag edits when the title is invalid' do
      original_tag = create(:library_tag)
      replacement_tag = create(:library_tag)
      original_date = Date.new(2021, 6, 15)
      item.update!(publishment_at: original_date, tag_ids: [original_tag.id])

      patch save_suggestion_path, params: { item: edited_fields.merge(title: '', tag_ids: [replacement_tag.id]) }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(item.reload.tag_ids).to eq([original_tag.id])
      expect(item.publishment_at).to eq(original_date)

      patch save_suggestion_path, params: { item: edited_fields }

      expect(response).to have_http_status(:see_other)
      expect(item.reload.publishment_at).to eq(original_date)
    end

    context 'with shelves' do
      let(:item) { create(:library_item, :guide) }
      let!(:balkans) { create(:library_region, name: 'Bałkany', shelf_number: 4, countries: %w[Serbia]) }
      let!(:poland) { create(:library_region, name: 'Polska', shelf_number: 2, countries: %w[Polska]) }
      let(:page) { Nokogiri::HTML(response.body) }
      let(:region_select) { page.at_css("form[action='#{save_suggestion_path}'] select[name='item[region_id]']") }

      def selected_option
        region_select.at_css('option[selected]')
      end

      it 'asks the model from the title only when told so, without scan ids' do
        allow(suggest_metadata).to receive(:call).and_return(Dry::Monads.Success({ title: 'Przewodnik' }))

        post suggest_path, params: { from_title: '1' }

        expect(suggest_metadata).to have_received(:call).with(item: item, scan_ids: nil, from_title: true).once
        expect(response).to have_http_status(:ok)
      end

      it 'does not take the title path unless from_title is 1' do
        allow(suggest_metadata).to receive(:call).and_return(Dry::Monads.Failure(:invalid_scans))

        post suggest_path, params: { from_title: '0', scan_ids: [scan.id.to_s] }

        expect(suggest_metadata).to have_received(:call).with(item: item, scan_ids: [scan.id.to_s]).once
      end

      it 'shows the suggested shelf preselected as a select of the shelves, marked as changed' do
        allow(suggest_metadata).to receive(:call).and_return(Dry::Monads.Success({ title: 'Przewodnik', region: 'Bałkany' }))

        post suggest_path, params: { from_title: '1' }

        expect(region_select.css('option').map(&:text)).to eq(['Bez półki', 'Półka 2 · Polska', 'Półka 4 · Bałkany'])
        expect(selected_option['value']).to eq(balkans.id.to_s)
        expect(page.at_css('label[for=item_region_id]').text).to include('Półka')
        expect(region_select.ancestors('.library-field').first['class']).to include('library-field--suggested')
        expect(item.reload.shelf).to be_nil
      end

      it 'keeps the current shelf when the model suggests none, and does not mark it changed' do
        item.update_columns(region_id: poland.id)
        allow(suggest_metadata).to receive(:call).and_return(Dry::Monads.Success({ title: item.title, region: nil }))

        post suggest_path, params: { from_title: '1' }

        expect(selected_option['value']).to eq(poland.id.to_s)
        expect(region_select.ancestors('.library-field').first['class']).not_to include('library-field--suggested')
      end

      it 'ignores a suggested name that is not a shelf any more' do
        allow(suggest_metadata).to receive(:call).and_return(Dry::Monads.Success({ title: 'Przewodnik', region: 'Usunięta' }))

        post suggest_path, params: { from_title: '1' }

        expect(selected_option).to be_nil
      end

      it 'saves the chosen shelf' do
        patch save_suggestion_path, params: { item: { title: item.title, region_id: balkans.id } }

        expect(response).to have_http_status(:see_other)
        expect(item.reload.shelf).to eq(balkans)
      end

      it 'does not save the old free-text region parameter' do
        patch save_suggestion_path, params: { item: { title: item.title, region: 'Tatry' } }

        expect(response).to have_http_status(:see_other)
        expect(item.reload.region_id).to be_nil
      end

      it 'returns 422 for a shelf on a book and keeps the choice in the form' do
        book = create(:library_item, :book)

        patch save_suggestion_admin_inventory_item_scans_path(inventory, book.id), params: { item: { title: book.title, region_id: balkans.id } }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.body).to include('Półkę ma tylko przewodnik.')
        expect(book.reload.shelf).to be_nil
      end
    end

    shared_examples 'blocked catalog suggestions' do
      it 'redirects suggestion requests without calling OpenAI' do
        post suggest_path, params: { scan_ids: [scan.id.to_s] }

        expect(response).to redirect_to(blocked_path)
        expect(response).to have_http_status(blocked_status)
      end

      it 'redirects save requests without writing catalog data' do
        expect do
          patch save_suggestion_path, params: { item: edited_fields }
        end.not_to change { item.reload.attributes }

        expect(response).to redirect_to(blocked_path)
        expect(response).to have_http_status(blocked_status)
      end
    end

    context 'without the library role' do
      let(:user) { create(:user) }
      let(:blocked_path) { root_path }
      let(:blocked_status) { :redirect }

      it_behaves_like 'blocked catalog suggestions'
    end

    context 'when the inventory is closed' do
      let(:inventory) { create(:library_inventory, :closed) }
      let(:blocked_path) { report_admin_inventory_path(inventory) }
      let(:blocked_status) { :see_other }

      it_behaves_like 'blocked catalog suggestions'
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

    context 'when returning to the book screen' do
      let(:book_path) { lookup_admin_inventory_path(inventory, number: item.item_id, selected_item_id: item.id) }

      it 'stores the scan and redirects with 303 to the lookup' do
        expect do
          post scans_path, params: { return_to: 'book', scan: { kind: 'contents', image: image } }
        end.to change { item.scans.count }.by(1)

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(book_path)
        expect(item.scans.sole.kind).to eq('contents')
      end

      it 'redirects back with a flash alert for an invalid kind instead of rendering' do
        expect do
          post scans_path, params: { return_to: 'book', scan: { kind: 'invalid', image: image } }
        end.not_to change(Library::ScanRecord, :count)

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(book_path)
        expect(flash[:alert]).to be_present
      end

      it 'redirects back with a flash alert for a second cover' do
        create(:library_scan, :cover, item: item)

        expect do
          post scans_path, params: { return_to: 'book', scan: { kind: 'cover', image: image } }
        end.not_to change { item.scans.count }

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(book_path)
        expect(flash[:alert]).to be_present
      end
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

    it 'replaces the image and redirects with 303 to the lookup when returning to the book screen' do
      replacement = Rack::Test::UploadedFile.new(
        StringIO.new(File.binread(image.path)), 'image/jpeg', original_filename: 'replacement.jpg'
      )

      expect do
        patch scan_path, params: { return_to: 'book', scan: { image: replacement } }
      end.to change { scan.reload.image.identifier }.from('library_scan.jpg').to('replacement.jpg')

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(
        lookup_admin_inventory_path(inventory, number: item.item_id, selected_item_id: item.id)
      )
    end

    it 'redirects back with a flash alert for a failed replacement when returning to the book screen' do
      expect do
        patch scan_path, params: { return_to: 'book', scan: {} }
      end.not_to change { scan.reload.attributes }

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to(
        lookup_admin_inventory_path(inventory, number: item.item_id, selected_item_id: item.id)
      )
      expect(flash[:alert]).to be_present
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
