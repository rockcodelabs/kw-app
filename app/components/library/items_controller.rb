module Library
  class ItemsController < ApplicationController
    include EitherMatcher
    append_view_path 'app/components'
    before_action :authenticate_user!
    before_action -> { authorize! :manage, ::Library::ItemRecord }, only: %i[new create edit update destroy]
    before_action :load_form_options, only: %i[new create edit update]

    def index
      redirect_to root_path, alert: "Musisz być aktywnym członkiem klubu" unless Membership::Activement.new(user: current_user).active?

      @q = ::Library::ItemRecord.ransack(params[:q])
      @q.sorts = 'updated_at desc' if @q.sorts.empty?
      @items = @q.result.includes(:scans, :authors).page(params[:page]).per(20)
      @country_options = ::Library::ItemRecord.country_options
      @region_options = ::Library::ItemRecord.region_options
    end

    def show
      redirect_to root_path, alert: "Musisz być aktywnym członkiem klubu" unless Membership::Activement.new(user: current_user).active?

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
      redirect_to root_path, alert: "Musisz być aktywnym członkiem klubu" unless Membership::Activement.new(user: current_user).active?

      @item = Library::ItemRecord.friendly.find(params[:id])
    end

    def update
      redirect_to root_path, alert: "Musisz być aktywnym członkiem klubu" unless Membership::Activement.new(user: current_user).active?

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
