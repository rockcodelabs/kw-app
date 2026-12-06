# frozen_string_literal: true

# The free-text `library_items.region` (filled only by the AI suggestion, never edited by hand) is replaced by the
# `region_id` shelf of docs/LIBRARY_REGIONS_PLAN.md. Production had no value in it (1096 items; one row held an
# empty string, checked 2026-12-03), so nothing is migrated. `down` brings the empty column back.
class RemoveRegionFromLibraryItems < ActiveRecord::Migration[7.0]
  def up
    remove_column :library_items, :region
  end

  def down
    add_column :library_items, :region, :string
  end
end
