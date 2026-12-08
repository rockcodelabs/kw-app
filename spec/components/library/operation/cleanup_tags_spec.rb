# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::Operation::CleanupTags do
  subject(:operation) { described_class.new }

  let!(:francja) { create(:library_tag, name: 'Francja') }
  let!(:france) { create(:library_tag, name: 'France') }
  let!(:tenerife) { create(:library_tag, name: 'Tenerife ') }
  let!(:tereryfa) { create(:library_tag, name: 'Tereryfa') }
  let!(:norwegia_top) { create(:library_tag, name: 'Norwegia') }
  let!(:norwegia_child) { create(:library_tag, name: 'Norwegia') }
  let!(:europa) { create(:library_tag, name: 'Europa') }
  let!(:both) { create(:library_item, title: 'Oba tagi', countries: []) }
  let!(:english_only) { create(:library_item, title: 'France only', countries: %w[Polska]) }
  let!(:typo) { create(:library_item, title: 'Tereryfa', countries: []) }

  before do
    norwegia_child.update_columns(parent_id: europa.id)
    both.tags << francja << france
    english_only.tags << france
    typo.tags << tereryfa
    create(:library_tag, name: 'Dolomites').update_columns(parent_id: france.id)
  end

  def tag_names(item)
    item.reload.tags.map(&:name).map(&:strip)
  end

  describe 'dry run (default)' do
    it 'reports the plan and changes nothing' do
      result = operation.call

      expect(result.success).to include(applied: false)
      expect(result.success[:merges].map { |row| row[:drop] }).to include('France', 'Tereryfa', 'Norwegia')
      expect(Library::TagRecord.count).to eq(8)
      expect(tag_names(english_only)).to eq(['France'])
      expect(english_only.reload.countries).to eq(%w[Polska])
    end
  end

  describe 'apply' do
    before { operation.call(apply: true) }

    it 'folds English and misspelled tags into the Polish ones' do
      expect(Library::TagRecord.pluck(:name).map(&:strip)).not_to include('France', 'Tereryfa')
      expect(tag_names(english_only)).to eq(['Francja'])
      expect(tag_names(both)).to eq(['Francja'])
      expect(tag_names(typo)).to eq(['Teneryfa'])
    end

    it 'renames Tenerife with its trailing space to Teneryfa' do
      expect(tenerife.reload.name).to eq('Teneryfa')
    end

    it 'merges two tags with the same name and keeps the one with most books, then children, then a parent' do
      expect(Library::TagRecord.where(name: 'Norwegia').pluck(:id)).to eq([norwegia_child.id])
    end

    it 'moves the children of a dropped tag under the kept tag' do
      expect(Library::TagRecord.find_by(name: 'Dolomites').parent_id).to eq(francja.id)
    end

    it 'adds the country of a country tag to its books and keeps the tag' do
      expect(english_only.reload.countries).to eq(%w[Polska Francja])
      expect(both.reload.countries).to eq(%w[Francja])
      expect(Library::TagRecord.exists?(name: 'Francja')).to be(true)
    end

    it 'never deletes books' do
      expect(Library::ItemRecord.count).to eq(3)
    end

    it 'is idempotent' do
      expect { operation.call(apply: true) }.not_to(change { [Library::TagRecord.count, Library::ItemTagsRecord.count] })
      expect(operation.call(apply: true).success).to include(renames: [], merges: [], country_updates: [])
    end
  end
end
