# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Regions::Operation::Destroy do
  subject(:operation) { described_class.new }

  it 'deletes an empty region together with its countries' do
    region = create(:library_region, countries: %w[Serbia Albania])

    result = operation.call(region: region)

    expect(result).to be_success
    expect(Library::RegionRecord.exists?(region.id)).to be(false)
    expect(Library::RegionCountryRecord.where(region_id: region.id)).to be_empty
  end

  it 'refuses while a book is on the shelf and keeps everything' do
    region = create(:library_region, countries: %w[Serbia])
    create(:library_item, :guide, shelf: region)

    expect(operation.call(region: region)).to eq(Dry::Monads::Failure(:in_use))

    expect(Library::RegionRecord.exists?(region.id)).to be(true)
    expect(region.reload.countries).to eq(%w[Serbia])
  end

  it 'deletes the region once its books were moved away' do
    region = create(:library_region)
    guide = create(:library_item, :guide, shelf: region)
    guide.update_columns(region_id: nil)

    expect(operation.call(region: region)).to be_success
  end

  it 'reports :in_use when a book is put on the shelf at the last moment (database foreign key)' do
    region = create(:library_region)
    allow(region.items).to receive(:exists?).and_return(false)
    allow(region).to receive(:destroy).and_raise(ActiveRecord::InvalidForeignKey)

    expect(operation.call(region: region)).to eq(Dry::Monads::Failure(:in_use))
  end
end
