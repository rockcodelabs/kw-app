# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Ability for the document archive' do
  subject(:ability) { Ability.new(user) }

  let(:document) { create(:archive_document) }
  let(:trashed_document) { create(:archive_document, :trashed) }
  let(:user) { nil }

  shared_examples 'no access to the archive' do
    %i[read index create update destroy restore purge].each do |action|
      it "cannot #{action} documents" do
        expect(ability.can?(action, Archive::DocumentRecord)).to be(false)
        expect(ability.can?(action, document)).to be(false)
      end
    end
  end

  context 'with an anonymous visitor' do
    it_behaves_like 'no access to the archive'
  end

  context 'with a plain active member' do
    let(:user) { create(:user, :with_membership) }

    it_behaves_like 'no access to the archive'
  end

  # Roles that already work with contractors or settlement contracts must not see the archive (decision 2).
  %i[marketing library business_courses financial_management secondary_management].each do |role|
    context "with the #{role} role" do
      let(:user) { create(:user, :with_membership, roles: [role.to_s]) }

      it_behaves_like 'no access to the archive'
    end
  end

  context 'with the office role' do
    let(:user) { create(:user, :with_office_role, :with_membership) }

    %i[read index create update].each do |action|
      it "can #{action} documents" do
        expect(ability.can?(action, Archive::DocumentRecord)).to be(true)
        expect(ability.can?(action, document)).to be(true)
      end
    end

    %i[destroy restore purge].each do |action|
      it "cannot #{action} documents" do
        expect(ability.can?(action, document)).to be(false)
        expect(ability.can?(action, trashed_document)).to be(false)
      end
    end

    it 'cannot read or update a trashed document' do
      expect(ability.can?(:read, trashed_document)).to be(false)
      expect(ability.can?(:update, trashed_document)).to be(false)
    end

    it 'finds only active documents through accessible_by' do
      document
      trashed_document

      expect(Archive::DocumentRecord.accessible_by(ability)).to contain_exactly(document)
    end
  end

  %w[office_king admin].each do |role|
    context "with the #{role} role" do
      let(:user) { create(:user, :with_membership, roles: [role]) }

      %i[read index create update destroy restore purge].each do |action|
        it "can #{action} documents, trashed ones too" do
          expect(ability.can?(action, Archive::DocumentRecord)).to be(true)
          expect(ability.can?(action, document)).to be(true)
          expect(ability.can?(action, trashed_document)).to be(true)
        end
      end
    end
  end
end
