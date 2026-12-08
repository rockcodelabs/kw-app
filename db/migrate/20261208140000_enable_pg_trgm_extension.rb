# frozen_string_literal: true

# The library search tolerates typos in titles (see docs/LIBRARY_INVENTORY_PLAN.md, step 12): trigram similarity
# through `pg_search`. A contrib extension shipped with PostgreSQL, nothing to install.
class EnablePgTrgmExtension < ActiveRecord::Migration[7.0]
  def change
    enable_extension 'pg_trgm'
  end
end
