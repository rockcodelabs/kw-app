# frozen_string_literal: true

module Library
  module Inventory
    module Operation
      class ManageScan
        include Dry::Monads[:result, :do]

        def call(inventory:, item:, action:, id: nil, kind: nil, image: nil, direction: nil)
          inventory.with_lock do
            return Failure(:closed) if inventory.closed?

            item.with_lock do
              scans = item.scans.to_a
              scan = scans.find { |entry| entry.id.to_s == id } if id
              return Failure(:not_found) if action != :create && !scan

              case action
              when :create
                yield validate_upload(image)
                return Failure(['Wybierz rodzaj zdjęcia']) unless ScanRecord.kinds.key?(kind)

                item.scans.create!(kind: kind, image: image, position: (scans.last&.position || 0) + 1)
              when :update
                yield validate_upload(image)
                scan.update!(image: image)
              when :destroy
                scan.destroy!
              when :move
                yield move(scans, scan, direction)
              end
            end
          end
          Success()
        rescue ActiveRecord::RecordInvalid => e
          Failure(e.record.errors.full_messages)
        end

        private

        def validate_upload(image)
          return Success() if image.is_a?(ActionDispatch::Http::UploadedFile)

          Failure(['Wybierz plik ze zdjęciem'])
        end

        def move(scans, scan, direction)
          offset = { 'up' => -1, 'down' => 1 }[direction]
          return Failure(['Nieprawidłowy kierunek']) unless offset

          index = scans.index(scan)
          neighbor = index + offset
          if neighbor.between?(0, scans.size - 1)
            scans[index], scans[neighbor] = scans[neighbor], scans[index]
            scans.each_with_index do |entry, position|
              entry.update!(position: position + 1) unless entry.position == position + 1
            end
          end
          Success()
        end
      end
    end
  end
end
