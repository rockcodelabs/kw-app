# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::FileStore do
  subject(:store) { described_class.new }

  let(:page) { create(:archive_page).reload }

  before { described_class.reset_connections! }

  after do
    described_class.reset_connections!
    page.file.remove!
  end

  describe '#read on local storage' do
    it 'returns the bytes, content type and file name of the stored page' do
      result = store.read(page)

      expect(result).to be_success
      file = result.value!
      expect(file[:data]).to eq(File.binread(page.file.path))
      expect(file[:content_type]).to eq('image/jpeg')
      expect(file[:filename]).to eq(page[:file])
    end

    it 'reads the thumbnail version' do
      file = store.read(page, version: :thumb).value!

      expect(file[:data]).to eq(File.binread(page.file.thumb.path))
      expect(file[:data].bytesize).to be < File.size(page.file.path)
    end

    it 'falls back to the original when the page has no such version' do
      expect(store.read(page, version: :nonexistent).value!).to include(data: File.binread(page.file.path))
    end

    it 'fails with :not_found when the page has no stored file' do
      empty = Archive::PageRecord.new(document: page.document)

      expect(store.read(empty)).to eq(Dry::Monads::Failure(:not_found))
    end

    it 'fails with :not_found when the file vanished from disk' do
      FileUtils.rm(page.file.path)

      expect(store.read(page)).to eq(Dry::Monads::Failure(:not_found))
    end
  end

  describe '#read on cloud storage' do
    let(:uploader) do
      double('uploader', fog_credentials: { provider: 'openstack' }, fog_directory: 'kw-app-cloud-private-staging',
                         versions: {})
    end
    let(:remote_file) { CarrierWave::Storage::Fog::File.new(uploader, nil, 'archive/pages/7/abc.jpg') }
    let(:cloud_page) { double('page', file: uploader) }
    let(:files) { double('files') }
    let(:directories) { double('directories') }
    let(:connection) { double('connection', directories: directories) }

    before do
      allow(uploader).to receive(:file).and_return(remote_file)
      # A CarrierWave Fog file answers blank? with true unless its size is known: seen on staging, where every read
      # of a stored page was "not found" because the store trusted present?.
      allow(remote_file).to receive(:blank?).and_return(true)
      allow(Fog::Storage).to receive(:new).with({ provider: 'openstack' }).and_return(connection)
      allow(directories).to receive(:new).with(key: 'kw-app-cloud-private-staging').and_return(double(files: files))
    end

    it 'reads the object by key, without listing the container' do
      allow(files).to receive(:get).with('archive/pages/7/abc.jpg').and_return(double(body: 'REMOTE BYTES'))

      result = store.read(cloud_page)

      expect(result.value!).to eq(data: 'REMOTE BYTES', content_type: 'image/jpeg', filename: 'abc.jpg')
      expect(directories).not_to respond_to(:get)
    end

    it 'reads the thumbnail by its own key' do
      thumb = CarrierWave::Storage::Fog::File.new(uploader, nil, 'archive/pages/7/thumb_abc.jpg')
      thumb_uploader = double('thumb uploader', file: thumb, fog_credentials: { provider: 'openstack' },
                                                fog_directory: 'kw-app-cloud-private-staging')
      allow(uploader).to receive(:versions).and_return(thumb: thumb_uploader)
      allow(files).to receive(:get).with('archive/pages/7/thumb_abc.jpg').and_return(double(body: 'THUMB'))

      expect(store.read(cloud_page, version: :thumb).value!).to include(data: 'THUMB', filename: 'thumb_abc.jpg')
    end

    it 'falls back to the original when the thumbnail object does not exist (a PDF has none)' do
      thumb = CarrierWave::Storage::Fog::File.new(uploader, nil, 'archive/pages/7/thumb_abc.pdf')
      allow(uploader).to receive(:versions).and_return(thumb: double('thumb uploader', file: thumb,
                                                                                      fog_credentials: { provider: 'openstack' },
                                                                                      fog_directory: 'kw-app-cloud-private-staging'))
      allow(files).to receive(:get).with('archive/pages/7/thumb_abc.pdf').and_return(nil)
      allow(files).to receive(:get).with('archive/pages/7/abc.jpg').and_return(double(body: 'ORIGINAL'))

      expect(store.read(cloud_page, version: :thumb).value!).to include(data: 'ORIGINAL')
    end

    it 'fails with :not_found when the page has no stored file (no identifier)' do
      allow(uploader).to receive(:file).and_return(nil)

      expect(store.read(cloud_page)).to eq(Dry::Monads::Failure(:not_found))
    end

    it 'fails with :not_found when the object does not exist' do
      allow(files).to receive(:get).and_return(nil)

      expect(store.read(cloud_page)).to eq(Dry::Monads::Failure(:not_found))
    end

    it 'fails with :storage_error when the storage is unreachable' do
      allow(files).to receive(:get).and_raise(Excon::Error::Timeout)

      expect(store.read(cloud_page)).to eq(Dry::Monads::Failure(:storage_error))
    end

    it 'logs in once and reuses the connection, so a list of thumbnails is not one login each' do
      allow(files).to receive(:get).and_return(double(body: 'BYTES'))

      3.times { store.read(cloud_page) }

      expect(Fog::Storage).to have_received(:new).once
    end

    it 'forgets the connection after a storage error, so the next read logs in again' do
      allow(files).to receive(:get).and_raise(Excon::Error::Timeout)
      store.read(cloud_page)
      allow(files).to receive(:get).and_return(double(body: 'BYTES'))

      expect(store.read(cloud_page)).to be_success
      expect(Fog::Storage).to have_received(:new).twice
    end

    it 'keeps a separate connection per set of credentials' do
      allow(files).to receive(:get).and_return(double(body: 'BYTES'))
      other = double('uploader', fog_credentials: { provider: 'openstack', region: 'other' },
                                 fog_directory: 'kw-app-cloud-private-staging', versions: {})
      other_file = CarrierWave::Storage::Fog::File.new(other, nil, 'archive/pages/7/abc.jpg')
      allow(other).to receive(:file).and_return(other_file)
      allow(other_file).to receive(:blank?).and_return(true)
      allow(Fog::Storage).to receive(:new).with({ provider: 'openstack', region: 'other' }).and_return(connection)

      store.read(cloud_page)
      store.read(double('page', file: other))

      expect(Fog::Storage).to have_received(:new).twice
    end
  end
end
