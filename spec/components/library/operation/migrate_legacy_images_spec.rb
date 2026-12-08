# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Operation::MigrateLegacyImages do
  subject(:operation) { described_class.new }

  let(:bytes) { File.binread(Rails.root.join('spec/fixtures/files/library_scan.jpg')) }
  let(:reader) { ->(_item, _name) { bytes } }

  def legacy_item(files, **attributes)
    item = create(:library_item, **attributes)
    item.update_columns(attachments: files)
    item.reload
  end

  let!(:two_images) { legacy_item(%w[a.jpg b.PNG], item_id: 11) }
  let!(:mixed) { legacy_item(%w[c.jpg guide.pdf d.gif], item_id: 12) }
  let!(:many) { legacy_item(%w[1.jpg 2.jpg 3.jpg 4.jpg 5.jpg 6.jpg 7.jpg], item_id: 13) }
  let!(:pdf_only) { legacy_item(%w[only.pdf], item_id: 14) }
  let!(:scanned) { legacy_item(%w[e.jpg], item_id: 15).tap { |item| create(:library_scan, item: item) } }
  let!(:plain) { create(:library_item, item_id: 16) }

  def row(result, item)
    result.success[:items].find { |entry| entry[:id] == item.id }
  end

  describe 'dry run (default)' do
    it 'reports what it would copy and writes nothing' do
      result = nil
      expect { result = operation.call(reader: ->(*) { raise 'must not read' }) }.not_to change(Library::ScanRecord, :count)

      expect(result.success).to include(applied: false, total: 5, would_copy: 3, has_scans: 1, no_images: 1, images: 8, left_over: 2)
      expect(row(result, two_images)).to include(status: :would_copy, copy: 2)
      expect(row(result, mixed)).to include(status: :would_copy, copy: 1, other_files: 2)
      expect(row(result, many)).to include(status: :would_copy, copy: 5, left_over: 2)
      expect(row(result, pdf_only)).to include(status: :no_images)
      expect(row(result, scanned)).to include(status: :has_scans)
    end
  end

  describe 'apply' do
    it 'creates `other` scans in order, at most five per item, and keeps the originals' do
      result = operation.call(apply: true, reader: reader)

      expect(result.success).to include(applied: true, copied: 3, failed: 0, images: 8)
      expect(two_images.scans.map { |scan| [scan.kind, scan.position] }).to eq([['other', 0], ['other', 1]])
      expect(two_images.scans.first.image.card.url).to be_present
      expect(mixed.scans.count).to eq(1)
      expect(many.scans.count).to eq(5)
      expect(pdf_only.scans.count).to eq(0)
      expect(scanned.scans.count).to eq(1)
      expect(Library::ItemRecord.find(two_images.id).read_attribute_before_type_cast(:attachments)).to eq(%w[a.jpg b.PNG].to_json)
    end

    it 'fails an item whose file is empty or missing in the storage, with a clear message' do
      result = operation.call(apply: true, reader: ->(*) { nil })

      expect(result.success).to include(failed: 3, copied: 0)
      expect(row(result, two_images)[:error]).to include('empty or missing')
      expect(Library::ScanRecord.count).to eq(1)
    end

    it 'is idempotent: a second run copies nothing' do
      operation.call(apply: true, reader: reader)

      expect { operation.call(apply: true, reader: reader) }.not_to change(Library::ScanRecord, :count)
    end

    it 'gives an item no scans when one of its files fails, and goes on with the others' do
      failing = lambda do |_item, name|
        raise Errno::ENOENT, 'gone' if name == 'b.PNG'

        bytes
      end

      result = operation.call(apply: true, reader: failing)

      expect(result.success).to include(failed: 1, copied: 2)
      expect(row(result, two_images)).to include(status: :failed)
      expect(row(result, two_images)[:error]).to include('gone')
      expect(two_images.scans.count).to eq(0)
      expect(mixed.scans.count).to eq(1)
    end
  end
end
