# frozen_string_literal: true

require 'rails_helper'

describe Membership::FeeYear do
  after { Timecop.return }

  before { Timecop.freeze('2026-12-07'.to_date) }

  describe '.options' do
    it 'offers the current and the next year' do
      expect(described_class.options).to eq([2026, 2027])
    end
  end

  describe '.resolve' do
    it 'keeps the current and the next year' do
      expect(described_class.resolve(2026)).to eq(2026)
      expect(described_class.resolve('2027')).to eq(2027)
    end

    it 'falls back to the current year when blank' do
      expect(described_class.resolve(nil)).to eq(2026)
      expect(described_class.resolve('')).to eq(2026)
    end

    it 'does not go into the past or too far into the future' do
      expect(described_class.resolve(2025)).to eq(2026)
      expect(described_class.resolve(2030)).to eq(2027)
    end
  end
end
