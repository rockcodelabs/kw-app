module Library
  class ItemsController < ApplicationController
    include EitherMatcher
    append_view_path 'app/components'
    before_action :authenticate_user!
    before_action :require_active_member, only: %i[index show edit update]
    before_action -> { authorize! :manage, ::Library::ItemRecord }, only: %i[new create edit update destroy]
    before_action :load_form_options, only: %i[new create edit update]

    def index
      @query = ::Library::Search::Query.new(search_params)
      @items = @query.call.includes(:scans, :authors).page(params[:page]).per(24)
      @country_options = ::Library::ItemRecord.country_options
      @region_options = ::Library::ItemRecord.region_options
      @tag_options = ::Library::TagRecord.where(id: ::Library::ItemTagsRecord.select(:tag_id)).order(:name)
    end

    def show
      @item = Library::ItemRecord.friendly.find(params[:id])
    end

    def new
      @item = Library::ItemRecord.new
    end

    def create
      @item = Library::ItemRecord.new(item_params)

      if @item.save
        redirect_to library_items_path, notice: 'Egzemplarz dodany!'
      else
        render :new
      end
    end

    def edit
      @item = Library::ItemRecord.friendly.find(params[:id])
    end

    def update
      @item = Library::ItemRecord.find(params[:id])

      if @item.update(item_params)
        redirect_to edit_library_item_path(@item), notice: 'Egzemplarz dodany!'
      else
        render :edit
      end
    end

    def destroy
      @item = Library::ItemRecord.find(params[:id])
      @item.destroy

      redirect_to library_items_path, notice: 'Usunięto!'
    end

    private

    def require_active_member
      return if Membership::Activement.new(user: current_user).active?

      redirect_to root_path, alert: 'Musisz być aktywnym członkiem klubu'
    end

    # Browsing the list starts with the guides; a search text or an explicit type (`all` too) is taken as it is.
    def search_params
      permitted = params.permit(:q, :type, :country, :shelf, :tag, :reading_room, :available, :sort).to_h
      permitted['type'] = 'guide' unless permitted.key?('type') || permitted['q'].present?
      permitted
    end

    def load_form_options
      @regions = ::Library::RegionRecord.ordered.to_a
      @inventory = ::Library::InventoryRecord.current
    end

    # Only a guide has a shelf (the phone screens enforce the same rule), so the shelf is dropped for other types.
    def item_params
      attributes = params.require(:item).permit(
        :title, :original_title, :description, :doc_type, :publisher, :edition_info, :publishment_at, :item_id,
        :reading_room, :region_id, authors_names: [], attachments: [], tag_ids: [], countries: [], disciplines: []
      )
      guide = attributes.key?(:doc_type) ? attributes[:doc_type] == 'guide' : @item&.guide?
      attributes[:region_id] = nil if attributes.key?(:region_id) && !guide
      attributes
    end
  end
end
