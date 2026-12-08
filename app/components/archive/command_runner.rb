# frozen_string_literal: true

require 'open3'

module Archive
  # Runs an external program (ImageMagick, Tesseract) safely: the arguments are passed as they are, never through a
  # shell, the output is read without blocking, and a program that runs too long is stopped.
  class CommandRunner
    class TimeoutError < StandardError; end

    Result = Struct.new(:stdout, :stderr, :status) do
      def success?
        status.success?
      end
    end

    GRACE_SECONDS = 2

    # Raises TimeoutError when the program runs longer than `timeout` seconds, and Errno::ENOENT when it is not
    # installed.
    def call(*command, timeout:, env: {})
      Open3.popen3(env, *command) do |stdin, stdout, stderr, thread|
        stdin.close
        readers = [Thread.new { stdout.read }, Thread.new { stderr.read }]
        begin
          finish(thread, command.first, timeout)
          Result.new(*readers.map { |reader| utf8(reader.value) }, thread.value)
        ensure
          readers.each(&:kill)
        end
      end
    end

    private

    def finish(thread, program, timeout)
      return if thread.join(timeout)

      stop(thread)
      raise TimeoutError, "#{program} took longer than #{timeout} s"
    end

    def stop(thread)
      Process.kill('TERM', thread.pid)
      Process.kill('KILL', thread.pid) unless thread.join(GRACE_SECONDS)
    rescue Errno::ESRCH
      nil
    end

    def utf8(text)
      text.to_s.dup.force_encoding(Encoding::UTF_8)
    end
  end
end
