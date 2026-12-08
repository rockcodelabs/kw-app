# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::OcrLock do
  def hold_lock_elsewhere
    other = ActiveRecord::Base.connection_pool.checkout
    other.select_value("SELECT pg_try_advisory_lock(#{described_class::KEY})")
    yield
  ensure
    other.execute("SELECT pg_advisory_unlock(#{described_class::KEY})")
    ActiveRecord::Base.connection_pool.checkin(other)
  end

  it 'runs the block and says it did' do
    ran = false

    expect(described_class.with { ran = true }).to be(true)
    expect(ran).to be(true)
  end

  it 'does not run the block while another connection holds the lock, and says so' do
    ran = false

    hold_lock_elsewhere do
      expect(described_class.with { ran = true }).to be(false)
    end

    expect(ran).to be(false)
  end

  it 'can be taken again after the block is done' do
    2.times { expect(described_class.with { :ok }).to be(true) }
  end

  it 'releases the lock when the block raises' do
    expect { described_class.with { raise 'boom' } }.to raise_error('boom')

    hold_lock_elsewhere { nil } # would fail to take the lock if it was still held
    expect(described_class.with { :ok }).to be(true)
  end

  it 'is free again once the other connection lets go' do
    hold_lock_elsewhere { nil }

    expect(described_class.with { :ok }).to be(true)
  end
end
