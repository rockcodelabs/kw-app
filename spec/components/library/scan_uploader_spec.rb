# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Library::ScanUploader do
  it 'stores and reloads the resized scan and both versions on local disk' do
    scan = create(:library_scan).reload
    image = scan.image

    expect(scan[:image]).to eq('library_scan.jpg')
    expect(image).to be_a(described_class)
    expect(File.dirname(image.path)).to end_with("/library/scans/#{scan.id}")
    expect(dimensions(image)).to eq([1000, 2000])
    expect(dimensions(image.thumb)).to eq([180, 180])
    expect(dimensions(image.card)).to eq([200, 400])
  ensure
    scan&.image&.remove!
  end

  it 'rejects a PDF disguised as a JPEG' do
    expect { cache_upload("%PDF-1.4\n", 'scan.jpg', 'image/jpeg') }.to raise_error(CarrierWave::IntegrityError)
  end

  it 'rejects SVG uploads' do
    svg = '<svg xmlns="http://www.w3.org/2000/svg"/>'

    expect { cache_upload(svg, 'scan.svg', 'image/svg+xml') }.to raise_error(CarrierWave::IntegrityError)
  end

  def cache_upload(contents, filename, content_type)
    Tempfile.create do |file|
      file.write(contents)
      file.rewind
      described_class.new.cache!(tempfile: file, filename: filename, content_type: content_type)
    end
  end

  def dimensions(uploader)
    expect(uploader.file).to be_a(CarrierWave::SanitizedFile)
    MiniMagick::Image.new(uploader.path).dimensions
  end
end
