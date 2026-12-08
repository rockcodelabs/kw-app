# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::FileBytes do
  let(:remote_file) { instance_double(CarrierWave::Storage::Fog::File) }
  let(:uploader) { instance_double(Library::ScanUploader, file: remote_file, url: 'https://storage.example/v1/scan.jpg') }

  it 'reads a local file directly' do
    scan = create(:library_scan)

    expect(described_class.read(scan.image)).to eq(File.binread(scan.image.path))
  end

  it 'downloads a remote file from its public URL instead of reading it' do
    stub_request(:get, 'https://storage.example/v1/scan.jpg').to_return(status: 200, body: 'JPEGDATA')

    expect(described_class.read(uploader)).to eq('JPEGDATA')
  end

  it 'returns nil when the download fails' do
    stub_request(:get, 'https://storage.example/v1/scan.jpg').to_return(status: 404)

    expect(described_class.read(uploader)).to be_nil
  end

  it 'returns nil on a network error' do
    stub_request(:get, 'https://storage.example/v1/scan.jpg').to_timeout

    expect(described_class.read(uploader)).to be_nil
  end

  it 'returns nil when there is no file' do
    expect(described_class.read(instance_double(Library::ScanUploader, file: nil))).to be_nil
  end
end
