# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::TextExtractor do
  subject(:extractor) { described_class.new(runner: runner) }

  let(:runner) { instance_double(Archive::CommandRunner) }
  let(:ok) { Archive::CommandRunner::Result.new('', '', instance_double(Process::Status, success?: true)) }
  let(:failed) { Archive::CommandRunner::Result.new('', 'error', instance_double(Process::Status, success?: false)) }

  def ocr_result(text)
    Archive::CommandRunner::Result.new(text, '', instance_double(Process::Status, success?: true))
  end

  describe 'with a stubbed runner' do
    it 'cleans the page, then reads it in Polish, and returns the text' do
      calls = []
      allow(runner).to receive(:call) do |*command, **options|
        calls << [command, options]
        command.first == 'tesseract' ? ocr_result("Umowa nr 1\n") : ok
      end

      result = extractor.call(data: 'JPEG BYTES')

      expect(result).to eq(Dry::Monads::Success('Umowa nr 1'))
      convert, tesseract = calls
      expect(convert.first.first).to eq('convert')
      expect(convert.first).to include('-colorspace', 'Gray', '-deskew', '-normalize', '-lat')
      expect(tesseract.first.first(2)).to eq(%w[tesseract] + [tesseract.first[1]])
      expect(tesseract.first.last(5)).to eq(%w[stdout -l pol --psm 3])
      expect(tesseract.second[:env]).to eq('OMP_THREAD_LIMIT' => '1')
      expect(tesseract.second[:timeout]).to eq(described_class::OCR_TIMEOUT)
    end

    it 'hands Tesseract the cleaned file that convert wrote, not the original' do
      files = {}
      allow(runner).to receive(:call) do |*command, **|
        if command.first == 'convert'
          files[:input] = command[1]
          files[:cleaned] = command.last
          files[:input_data] = File.binread(command[1])
          ok
        else
          files[:ocr_input] = command[1]
          ocr_result('x')
        end
      end

      extractor.call(data: 'JPEG BYTES')

      expect(files[:input_data]).to eq('JPEG BYTES')
      expect(files[:ocr_input]).to eq(files[:cleaned])
      expect(files[:cleaned]).not_to eq(files[:input])
    end

    it 'removes its temporary files afterwards, also after a failure' do
      paths = []
      allow(runner).to receive(:call) do |*command, **|
        paths << command[1]
        failed
      end

      extractor.call(data: 'JPEG BYTES')

      expect(paths).not_to be_empty
      expect(paths.map { |path| File.exist?(path) }).to all(be(false))
    end

    it 'fails with :failed when the cleaning step fails, without reading' do
      allow(runner).to receive(:call).and_return(failed)

      expect(extractor.call(data: 'x')).to eq(Dry::Monads::Failure(:failed))
      expect(runner).to have_received(:call).once
    end

    it 'fails with :failed when Tesseract fails' do
      allow(runner).to receive(:call) { |*command, **| command.first == 'tesseract' ? failed : ok }

      expect(extractor.call(data: 'x')).to eq(Dry::Monads::Failure(:failed))
    end

    it 'fails with :timeout when a step takes too long' do
      allow(runner).to receive(:call).and_raise(Archive::CommandRunner::TimeoutError)

      expect(extractor.call(data: 'x')).to eq(Dry::Monads::Failure(:timeout))
    end

    it 'fails with :not_installed when a program is missing' do
      allow(runner).to receive(:call).and_raise(Errno::ENOENT)

      expect(extractor.call(data: 'x')).to eq(Dry::Monads::Failure(:not_installed))
    end

    it 'removes the noise before the threshold (a noisy photo made Tesseract run for minutes)' do
      commands = []
      allow(runner).to receive(:call) do |*command, **|
        commands << command
        command.first == 'tesseract' ? ocr_result('x') : ok
      end

      extractor.call(data: 'x')

      cleaning = commands.first
      expect(cleaning).to include('-median', '-lat')
      expect(cleaning.index('-median')).to be < cleaning.index('-lat')
    end

    describe 'when reading takes too long (a heavy photo)' do
      def stub_runner(timeouts:, commands:)
        tesseract_calls = 0
        allow(runner).to receive(:call) do |*command, **options|
          commands << [command, options]
          next ok unless command.first == 'tesseract'

          tesseract_calls += 1
          raise Archive::CommandRunner::TimeoutError if timeouts.include?(tesseract_calls)

          ocr_result('Umowa z drugiej próby')
        end
      end

      it 'tries again once with a light cleaning (smaller, no threshold) and returns that text' do
        commands = []
        stub_runner(timeouts: [1], commands: commands)

        result = extractor.call(data: 'x')

        expect(result).to eq(Dry::Monads::Success('Umowa z drugiej próby'))
        converts = commands.map(&:first).select { |command| command.first == 'convert' }
        expect(converts.size).to eq(2)
        expect(converts.first).to include('-lat')
        expect(converts.last).to include('-resize', '1200x')
        expect(converts.last).not_to include('-lat')
      end

      it 'also tries again when the cleaning itself takes too long' do
        convert_calls = 0
        allow(runner).to receive(:call) do |*command, **|
          next ocr_result('ok') if command.first == 'tesseract'

          convert_calls += 1
          raise Archive::CommandRunner::TimeoutError if convert_calls == 1

          ok
        end

        expect(extractor.call(data: 'x')).to eq(Dry::Monads::Success('ok'))
        expect(convert_calls).to eq(2)
      end

      it 'gives up with :timeout when the second try takes too long as well, after only two tries' do
        commands = []
        stub_runner(timeouts: [1, 2], commands: commands)

        expect(extractor.call(data: 'x')).to eq(Dry::Monads::Failure(:timeout))
        expect(commands.count { |command, _| command.first == 'tesseract' }).to eq(2)
      end

      it 'does not try again when Tesseract fails for another reason' do
        commands = []
        allow(runner).to receive(:call) do |*command, **|
          commands << command
          command.first == 'tesseract' ? failed : ok
        end

        expect(extractor.call(data: 'x')).to eq(Dry::Monads::Failure(:failed))
        expect(commands.size).to eq(2)
      end

      it 'uses the same limits on both tries, so one page holds the reading lock for a bounded time' do
        commands = []
        stub_runner(timeouts: [1], commands: commands)

        extractor.call(data: 'x')

        timeouts = commands.map { |_, options| options[:timeout] }
        expect(timeouts).to eq([described_class::CONVERT_TIMEOUT, described_class::OCR_TIMEOUT] * 2)
        expect(2 * (described_class::CONVERT_TIMEOUT + described_class::OCR_TIMEOUT)).to be <= 180
      end
    end

    it 'refuses to run without any data' do
      expect(extractor.call(data: '')).to eq(Dry::Monads::Failure(:failed))
      expect(extractor.call(data: nil)).to eq(Dry::Monads::Failure(:failed))
    end
  end

  describe 'cleaning the text' do
    def clean(text)
      allow(runner).to receive(:call) { |*command, **| command.first == 'tesseract' ? ocr_result(text) : ok }
      extractor.call(data: 'x').value!
    end

    it 'drops the form feed Tesseract adds and trims the ends' do
      expect(clean("  Treść\f\n\n")).to eq('Treść')
    end

    it 'unifies line endings and squeezes long runs of blank lines' do
      expect(clean("a\r\nb\n\n\n\n\nc")).to eq("a\nb\n\nc")
    end

    it 'removes NUL and other control characters, which the database cannot store' do
      expect(clean("a\u0000b\u0007c\td")).to eq("abc\td")
    end

    it 'keeps Polish letters' do
      expect(clean('Żółciński zażółć gęślą jaźń')).to eq('Żółciński zażółć gęślą jaźń')
    end

    it 'repairs text that is not valid UTF-8' do
      expect(clean("ok \xFF\xFE end".b)).to eq('ok  end')
    end

    it 'limits the text to a sane length' do
      expect(clean('a' * 500_000).size).to eq(described_class::MAX_LENGTH)
    end

    it 'returns an empty string for a blank page' do
      expect(clean("\f")).to eq('')
    end
  end

  describe 'with the real programs' do
    # Needs `tesseract` with Polish data (installed in the Docker image, see Dockerfile); skipped where it is not.
    def installed?
      system('tesseract', '--list-langs', out: File::NULL, err: File::NULL) &&
        `tesseract --list-langs 2>&1`.split.include?('pol')
    end

    def fixture(name)
      File.binread(Rails.root.join('spec/fixtures/files', name))
    end

    before { skip 'tesseract with Polish data is not installed here' unless installed? }

    it 'reads a clean page: kind, date, number, NIP, names and Polish letters' do
      text = described_class.new.call(data: fixture('archive_text_page.jpg')).value!

      expect(text).to include('UMOWA O DZIEŁO', '12.03.2026', 'UM/12/2026', '675-123-45-67')
      expect(text).to match(/Wojciech żółciński/i)
      expect(text).to include('Klubem Wysokogórskim')
    end

    it 'reads a tilted, shadowed, noisy phone photo of the same page (the cleaning step)' do
      text = described_class.new.call(data: fixture('archive_text_phone.jpg')).value!

      expect(text).to include('UMOWA')
      expect(text).to match(/2026/)
      expect(text.scan(/[[:alpha:]]+/).size).to be > 60
    end

    it 'finds the text of a page with no text as an empty or near empty result, not an error' do
      result = described_class.new.call(data: File.binread(Rails.root.join('spec/fixtures/files/archive_page.jpg')))

      expect(result).to be_success
      expect(result.value!.scan(/[[:alpha:]]{4,}/)).to be_empty
    end
  end
end
