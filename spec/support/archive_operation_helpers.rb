# frozen_string_literal: true

# Shared helpers for the archive operation and request specs: uploaded files and the files that ended up in storage.
module ArchiveOperationHelpers
  def image_upload
    Rack::Test::UploadedFile.new(Rails.root.join('spec/fixtures/files/archive_page.jpg').to_s, 'image/jpeg')
  end

  def svg_upload
    temp_upload('bad.svg', '<svg xmlns="http://www.w3.org/2000/svg"/>', 'image/svg+xml')
  end

  def pdf_upload
    temp_upload('letter.pdf', "%PDF-1.4\n%%EOF\n", 'application/pdf')
  end

  def temp_upload(name, contents, content_type)
    file = Tempfile.new([File.basename(name, '.*'), File.extname(name)])
    file.write(contents)
    file.close
    (@temp_files ||= []) << file
    Rack::Test::UploadedFile.new(file.path, content_type)
  end

  def stored_page_files
    Dir.glob(Rails.root.join('tmp/test_uploads/archive/pages/**/*')).select { |path| File.file?(path) }
  end

  def clean_archive_uploads
    FileUtils.rm_rf(Rails.root.join('tmp/test_uploads/archive'))
    (@temp_files || []).each(&:unlink)
  end
end

ARCHIVE_UPLOAD_SPECS = %r{spec/(components/archive|requests/archive|tasks/archive)}

RSpec.configure do |config|
  config.include ArchiveOperationHelpers, file_path: ARCHIVE_UPLOAD_SPECS
  # Before and after: a spec that does not clean up after itself must not leak files into the next one (the order is
  # random), and the folder is shared by every archive spec.
  config.before(:each, file_path: ARCHIVE_UPLOAD_SPECS) { clean_archive_uploads }
  config.after(:each, file_path: ARCHIVE_UPLOAD_SPECS) { clean_archive_uploads }
end

# The archive pages use the main layout (top bar, Foundation), which includes the whole application script; compiling
# it needs a JavaScript runtime that the specs do not have. The pages never depend on its content here.
RSpec.configure do |config|
  config.before(:each, type: :request, file_path: ARCHIVE_UPLOAD_SPECS) do
    allow_any_instance_of(ActionView::Base).to receive(:javascript_include_tag).and_return('')
  end
end
