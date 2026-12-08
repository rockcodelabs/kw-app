# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'

RSpec.describe Archive::PageUploader do
  let(:workdir) { Dir.mktmpdir('archive-uploader') }
  let(:stored_pages) { [] }

  after do
    stored_pages.each { |page| page.file.remove! }
    FileUtils.remove_entry(workdir)
  end

  def convert(*args)
    system('convert', *args, exception: true)
  end

  def make_image(name, *args)
    path = File.join(workdir, name)
    convert('-size', '600x400', 'xc:white', '-fill', 'black', '-draw', 'rectangle 10,10 200,80', *args, path)
    path
  end

  def upload(path, content_type)
    Rack::Test::UploadedFile.new(path, content_type)
  end

  # Writes what a phone writes into a JPEG: an EXIF block (rotation, device name) and a comment, inserted right
  # after the start-of-image marker. Built by hand so no EXIF tool is needed.
  def add_phone_metadata(path, orientation:, make: 'SECRETPHONE', comment: 'lat=50.06,lon=19.94')
    make_bytes = "#{make}\0".b
    tiff = 'II'.b + [42, 8, 2].pack('vVv')
    tiff << [0x0112, 3, 1, orientation, 0].pack('vvVvv')
    tiff << [0x010F, 2, make_bytes.bytesize, 38, 0].pack('vvVVV') << make_bytes
    exif = "Exif\0\0".b + tiff
    segments = "\xFF\xE1".b + [exif.bytesize + 2].pack('n') + exif
    segments << "\xFF\xFE".b + [comment.bytesize + 2].pack('n') + comment.b
    jpeg = File.binread(path)
    File.binwrite(path, jpeg[0, 2] + segments + jpeg[2..])
  end

  def store(path, content_type)
    page = create(:archive_page, file: upload(path, content_type)).reload
    stored_pages << page
    page
  end

  def info(uploader)
    expect(uploader.file).to be_a(CarrierWave::SanitizedFile)
    MiniMagick::Image.new(uploader.path)
  end

  describe 'a JPEG page' do
    it 'is stored under a random name in the page folder, with a thumbnail' do
      page = create(:archive_page).reload
      stored_pages << page

      expect(page[:file]).to match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\.jpg\z/)
      expect(File.dirname(page.file.path)).to end_with("/archive/pages/#{page.id}")
      expect(info(page.file).type).to eq('JPEG')
      expect(info(page.file.thumb).dimensions).to eq([180, 180])
    end

    it 'does not keep the original file name' do
      page = store(make_image('Umowa-Kowalski-IMG_0042.jpg'), 'image/jpeg')

      expect(page[:file]).not_to include('Kowalski')
      expect(page[:file]).not_to include('IMG_0042')
    end

    it 'shrinks a big photo to at most 3000 px on the long side' do
      page = store(make_image('big.jpg', '-resize', '4032x3024!'), 'image/jpeg')

      expect(info(page.file).dimensions.max).to eq(3000)
    end

    it 'does not enlarge a small photo' do
      page = store(make_image('small.jpg'), 'image/jpeg')

      expect(info(page.file).dimensions).to eq([600, 400])
    end
  end

  describe 'phone photo handling' do
    it 'applies the EXIF rotation, so the stored page is upright' do
      path = make_image('rotated.jpg')
      add_phone_metadata(path, orientation: 6)
      expect(MiniMagick::Image.new(path)['%[orientation]']).to eq('RightTop')
      expect(MiniMagick::Image.new(path).dimensions).to eq([600, 400])

      page = store(path, 'image/jpeg')

      expect(info(page.file).dimensions).to eq([400, 600])
      expect(info(page.file)['%[orientation]']).to be_in(%w[TopLeft Undefined])
    end

    it 'removes metadata (EXIF device data, comments) such as the GPS location' do
      path = make_image('located.jpg')
      add_phone_metadata(path, orientation: 1)
      expect(File.binread(path)).to include('SECRETPHONE').and include('lat=50.06')

      page = store(path, 'image/jpeg')

      [page.file, page.file.thumb].each do |stored|
        bytes = File.binread(stored.path)
        expect(bytes).not_to include('SECRETPHONE')
        expect(bytes).not_to include('lat=50.06')
        expect(bytes).not_to include('Exif')
      end
    end

    it 'converts a PNG to JPEG' do
      page = store(make_image('scan.png'), 'image/png')

      expect(page[:file]).to end_with('.jpg')
      expect(info(page.file).type).to eq('JPEG')
    end

    it 'converts an iPhone HEIC photo to JPEG' do
      skip 'ImageMagick has no HEIC support here' unless `convert -list format`.match?(/\bHEIC\b/)

      # A listed format is not always writable (no HEIC encoder installed): then the fixture cannot be made.
      heic = begin
        make_image('IMG_0001.heic')
      rescue StandardError
        skip 'ImageMagick cannot write HEIC here'
      end

      page = store(heic, 'image/heic')

      expect(page[:file]).to end_with('.jpg')
      expect(info(page.file).type).to eq('JPEG')
      expect(info(page.file).dimensions).to eq([600, 400])
      expect(page.content_type).to eq('image/jpeg')
    end
  end

  describe 'a PDF page' do
    let(:pdf) { "%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n" }

    it 'is stored untouched, without a thumbnail' do
      path = File.join(workdir, 'letter.pdf')
      File.write(path, pdf)

      page = store(path, 'application/pdf')

      expect(page[:file]).to end_with('.pdf')
      expect(File.read(page.file.path)).to eq(pdf)
      expect(page.file.thumb.file).to be_nil
      expect(page.content_type).to eq('application/pdf')
    end
  end

  describe 'a page loaded from cloud storage' do
    let(:model) { Archive::PageRecord.new }

    def cloud_uploader(key)
      uploader = described_class.new(model, :file)
      remote = CarrierWave::Storage::Fog::File.new(uploader, nil, key)
      # A cloud file has no content type until it is fetched (seen on staging): the version rules must not need it.
      allow(remote).to receive(:content_type).and_return(nil)
      allow(uploader).to receive(:file).and_return(remote)
      uploader
    end

    it 'has its thumbnail active, so it is read and, on removal, deleted with the page' do
      expect(cloud_uploader('archive/pages/7/abc.jpg').version_active?(:thumb)).to be(true)
    end

    it 'has no thumbnail for a PDF' do
      expect(cloud_uploader('archive/pages/7/abc.pdf').version_active?(:thumb)).to be(false)
    end
  end

  describe 'rejected files' do
    def cache_upload(contents, filename, content_type)
      Tempfile.create do |file|
        file.binmode
        file.write(contents)
        file.rewind
        described_class.new.cache!(tempfile: file, filename: filename, content_type: content_type)
      end
    end

    it 'rejects SVG' do
      expect { cache_upload('<svg xmlns="http://www.w3.org/2000/svg"/>', 'a.svg', 'image/svg+xml') }
        .to raise_error(CarrierWave::IntegrityError)
    end

    it 'stores a PDF that has a .jpg name as a PDF (the content decides, not the name)' do
      path = File.join(workdir, 'page.jpg')
      File.write(path, "%PDF-1.4\n%%EOF\n")

      page = store(path, 'image/jpeg')

      expect(page[:file]).to end_with('.pdf')
      expect(page.content_type).to eq('application/pdf')
    end

    it 'stores an image that has a .pdf name as a clean JPEG' do
      png = make_image('page.png')
      renamed = File.join(workdir, 'page.pdf')
      FileUtils.cp(png, renamed)

      page = store(renamed, 'application/pdf')

      expect(page[:file]).to end_with('.jpg')
      expect(info(page.file).type).to eq('JPEG')
    end

    it 'rejects other documents and archives' do
      expect { cache_upload('plain text', 'notes.txt', 'text/plain') }.to raise_error(CarrierWave::IntegrityError)
      expect { cache_upload('PK', 'a.zip', 'application/zip') }.to raise_error(CarrierWave::IntegrityError)
    end

    it 'rejects a file over 15 MB' do
      big = "%PDF-1.4\n#{'0' * 15.megabytes}"

      expect { cache_upload(big, 'big.pdf', 'application/pdf') }.to raise_error(CarrierWave::IntegrityError)
    end
  end

  describe '.private_container' do
    it 'names a separate private container per environment' do
      expect(described_class.private_container('staging')).to eq('kw-app-cloud-private-staging')
      expect(described_class.private_container('production')).to eq('kw-app-cloud-private-production')
    end
  end

  describe 'storage' do
    it 'is local disk outside staging and production' do
      expect(described_class.storage).to eq(CarrierWave::Storage::File)
    end

    %w[staging production].each do |environment|
      it "is a private, separate container in #{environment}" do
        uploader = Class.new(described_class) { configure_storage(environment) }

        expect(uploader.storage).to eq(CarrierWave::Storage::Fog)
        expect(uploader.fog_public).to be(false)
        expect(uploader.fog_directory).to eq("kw-app-cloud-private-#{environment}")
      end
    end
  end
end
