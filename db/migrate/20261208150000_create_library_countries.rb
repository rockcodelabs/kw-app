# frozen_string_literal: true

# Countries added by the librarian on top of the fixed Library::Catalog::COUNTRIES list (name and ISO 3166-1
# alpha-2 code, the code gives the flag and the country label).
class CreateLibraryCountries < ActiveRecord::Migration[7.0]
  def change
    create_table :library_countries do |t|
      t.string :name, null: false
      t.string :code, limit: 2, null: false
      t.timestamps
    end
    add_index :library_countries, 'lower(name)', unique: true, name: 'index_library_countries_on_lower_name'
    add_index :library_countries, :code, unique: true
  end
end
