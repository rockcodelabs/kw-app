# frozen_string_literal: true

# Regions are the physical shelves of the library (see docs/LIBRARY_REGIONS_PLAN.md). A country belongs to
# at most one region, which the unique index on `country` enforces. The old free-text `library_items.region`
# column stays until the AI suggestion stops using it.
class CreateLibraryRegions < ActiveRecord::Migration[7.0]
  def change
    create_table :library_regions do |t|
      t.string :name, null: false
      t.integer :shelf_number, null: false
      t.timestamps
    end
    add_index :library_regions, :name, unique: true
    add_index :library_regions, :shelf_number, unique: true

    create_table :library_region_countries do |t|
      t.references :region, null: false, foreign_key: { to_table: :library_regions }, index: true
      t.string :country, null: false
      t.timestamps
    end
    add_index :library_region_countries, :country, unique: true

    add_reference :library_items, :region, foreign_key: { to_table: :library_regions, on_delete: :restrict }, index: true
  end
end
