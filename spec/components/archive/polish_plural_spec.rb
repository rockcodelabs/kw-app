# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::PolishPlural do
  def forms(count)
    described_class.call(count, 'strona', 'strony', 'stron')
  end

  it 'uses the singular only for 1' do
    expect(forms(1)).to eq('strona')
  end

  it 'uses the few form for 2-4, 22-24, 32-34' do
    expect([2, 3, 4, 22, 23, 24, 32].map { |count| forms(count) }).to all(eq('strony'))
  end

  it 'uses the many form for 0, 5-21 (including 12-14), 25-31' do
    expect([0, 5, 11, 12, 13, 14, 15, 20, 21, 25, 31].map { |count| forms(count) }).to all(eq('stron'))
  end
end
