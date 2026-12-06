# frozen_string_literal: true

module Library
  module Admin
    # Administration of the regions = the physical shelves of the library (librarian role only).
    class RegionsController < ::Admin::BaseController
      layout 'library'
      append_view_path 'app/components'

      before_action :authenticate_user!
      before_action :authorize_library_management!
      before_action :load_region, only: %i[edit update destroy]

      def index
        @regions = Library::RegionRecord.ordered.includes(:region_countries).to_a
        @item_counts = Library::ItemRecord.where.not(region_id: nil).group(:region_id).count
        @countries_without_region = Library::Catalog::COUNTRIES - @regions.flat_map(&:countries)
      end

      def new
        @region = Library::RegionRecord.new(shelf_number: (Library::RegionRecord.maximum(:shelf_number) || 0) + 1)
        load_country_owners
      end

      def create
        result = Library::Regions::Operation::Save.new.call(attributes: region_params)
        return redirect_to(admin_regions_path, notice: "Dodano półkę: #{result.success.label}") if result.success?

        render_invalid_form(:new, result.failure.last)
      end

      def edit
        load_country_owners
      end

      def update
        result = Library::Regions::Operation::Save.new.call(attributes: region_params, region: @region)
        return redirect_to(admin_regions_path, notice: "Zapisano półkę: #{result.success.label}") if result.success?

        render_invalid_form(:edit, result.failure.last)
      end

      def destroy
        label = @region.label
        books = @region.items.count
        result = Library::Regions::Operation::Destroy.new.call(region: @region)

        if result.success?
          redirect_to admin_regions_path, notice: "Usunięto półkę: #{label}", status: :see_other
        else
          redirect_to admin_regions_path, status: :see_other,
                                          alert: "Na tej półce stoją jeszcze książki (#{books}). Przenieś je na inną półkę i spróbuj ponownie."
        end
      end

      private

      def authorize_library_management!
        authorize! :manage, Library::ItemRecord
      end

      def load_region
        @region = Library::RegionRecord.find(params[:id])
      end

      def region_params
        params.require(:region).permit(:name, :shelf_number, countries: [])
      end

      # { 'Serbia' => 'Bałkany' }: countries that sit on another shelf, shown disabled in the form.
      def load_country_owners
        @country_owners = Library::RegionCountryRecord.includes(:region).where.not(region_id: @region.id)
                                                      .to_h { |record| [record.country, record.region.name] }
      end

      def render_invalid_form(template, region)
        @region = region
        load_country_owners
        render template, status: :unprocessable_entity
      end
    end
  end
end
