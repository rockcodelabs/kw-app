# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::Guess::Nips do
  def guess(text)
    described_class.call(text)
  end

  it 'reads a NIP written in any common way' do
    expect(guess('NIP 5252248481')).to eq(%w[5252248481])
    expect(guess('NIP: 525-224-84-81')).to eq(%w[5252248481])
    expect(guess('NIP 525 224 84 81')).to eq(%w[5252248481])
    expect(guess('NIP PL5252248481')).to eq(%w[5252248481])
    expect(guess('525-22-48-481, REGON 012345678')).to eq(%w[5252248481])
  end

  it 'only accepts numbers with a correct check digit, so random digits are not taken' do
    expect(guess('NIP 5252248482')).to be_empty
    expect(guess('NIP 675-123-45-67')).to be_empty
  end

  it 'does not take the digits of a phone, an account, a date or a postal code' do
    expect(guess('tel. 85 66 54 549, kod 15-097, konto 12 1090 1014 0000 0712 1981 2874')).to be_empty
    expect(guess('Kraków, 12.03.2026')).to be_empty
  end

  it 'finds several and keeps each once, in the order of the text' do
    text = 'NIP 5252248481 oraz NIP 525-224-84-81 oraz NIP 7742901216'

    expect(guess(text)).to eq(%w[5252248481 7742901216])
  end

  it 'finds at most four' do
    text = %w[5252248481 7742901216 1132453785 5260250995 9542741772].map { |nip| "NIP #{nip}" }.join(' ')

    expect(guess(text).size).to be <= 4
  end

  it 'finds nothing in blank text or nil' do
    expect(guess('')).to eq([])
    expect(guess(nil)).to eq([])
  end
end
