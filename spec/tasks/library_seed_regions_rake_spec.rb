# frozen_string_literal: true

require 'rails_helper'
require 'rake'

RSpec.describe 'library:seed_regions rake task' do
  let(:task) { Rake::Task['library:seed_regions'] }

  before do
    Rails.application.load_tasks unless Rake::Task.task_defined?('library:seed_regions')
    task.reenable
  end

  after { ENV.delete('APPLY') }

  it 'is a dry run by default and prints the plan' do
    expect { task.invoke }.to output(/Bałkany.*DRY RUN: nothing was written/m).to_stdout
    expect(Library::RegionRecord.count).to eq(0)
  end

  it 'writes only with APPLY=1' do
    ENV['APPLY'] = '1'

    expect { task.invoke }.to output(/APPLIED: 11 created, 0 completed/).to_stdout
    expect(Library::RegionRecord.count).to eq(11)
  end

  it 'does not write for any other APPLY value' do
    ENV['APPLY'] = 'true'

    expect { task.invoke }.to output(/DRY RUN/).to_stdout
    expect(Library::RegionRecord.count).to eq(0)
  end

  it 'prints skipped countries and conflicts so nothing is silent' do
    create(:library_region, name: 'Moja', shelf_number: 50, countries: %w[Albania])
    create(:library_region, name: 'Cudza', shelf_number: 2)

    expect { task.invoke }.to output(/Polska: CONFLICT.*"Cudza".*skipped Albania \(already on shelf "Moja"\)/m).to_stdout
  end

  it 'aborts with a message when the operation fails' do
    allow_any_instance_of(Library::Regions::Operation::Seed)
      .to receive(:call).and_return(Dry::Monads::Failure(error: 'X', message: 'boom'))

    expect { task.invoke }.to raise_error(SystemExit).and output(/FAILED, nothing was changed/).to_stderr
  end
end
