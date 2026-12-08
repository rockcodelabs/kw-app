# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::CommandRunner do
  subject(:runner) { described_class.new }

  it 'runs a program and returns its output and whether it succeeded' do
    result = runner.call('echo', 'zażółć gęślą jaźń', timeout: 5)

    expect(result.stdout).to eq("zażółć gęślą jaźń\n")
    expect(result.stderr).to eq('')
    expect(result).to be_success
  end

  it 'reports a failing program with its error output' do
    result = runner.call('sh', '-c', 'echo boom >&2; exit 3', timeout: 5)

    expect(result).not_to be_success
    expect(result.stderr).to eq("boom\n")
  end

  it 'passes arguments as they are, never through a shell' do
    result = runner.call('echo', '$(whoami); `id` > /tmp/x', timeout: 5)

    expect(result.stdout).to eq("$(whoami); `id` > /tmp/x\n")
  end

  it 'passes environment variables to the program' do
    result = runner.call('sh', '-c', 'echo "$OMP_THREAD_LIMIT"', env: { 'OMP_THREAD_LIMIT' => '1' }, timeout: 5)

    expect(result.stdout).to eq("1\n")
  end

  it 'reads a lot of output without blocking' do
    result = runner.call('sh', '-c', 'head -c 2000000 /dev/zero | tr "\\0" "a"', timeout: 10)

    expect(result.stdout.bytesize).to eq(2_000_000)
  end

  it 'stops a program that runs too long and says so' do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    expect { runner.call('sleep', '30', timeout: 0.5) }.to raise_error(described_class::TimeoutError)
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 5
  end

  it 'lets a missing program raise, so the caller can tell it is not installed' do
    expect { runner.call('no-such-program-12345', timeout: 5) }.to raise_error(Errno::ENOENT)
  end
end
