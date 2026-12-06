module Olx
  class SaleAnnouncementsController < ApplicationController
    append_view_path 'app/components'

    PER_PAGE = 24

    before_action :require_login, only: %i[new create edit update destroy]
    before_action :set_sale_announcement, only: %i[show edit update destroy]
    before_action -> { authorize! :update, @sale_announcement }, only: %i[edit update]
    before_action -> { authorize! :destroy, @sale_announcement }, only: :destroy

    def index
      @query = params[:q].to_s.strip
      @sort = ::Olx::SaleAnnouncementRecord::SORTS.key?(params[:sort]) ? params[:sort] : 'newest'
      @mine = user_signed_in? && params[:mine].present?

      @sale_announcements = visible_announcements
                            .matching(@query)
                            .sorted_by(@sort)
                            .page(params[:page]).per(PER_PAGE)
    end

    def show; end

    def new
      authorize! :create, Olx::SaleAnnouncementRecord

      @sale_announcement = Olx::SaleAnnouncementRecord.new
    end

    def create
      authorize! :create, Olx::SaleAnnouncementRecord

      @sale_announcement = Olx::SaleAnnouncementRecord.new(announcement_params)
      @sale_announcement.user = current_user

      if @sale_announcement.save
        redirect_to olx_sale_announcements_path, notice: "Dodano"
      else
        render :new
      end
    end

    def edit; end

    def update
      if @sale_announcement.update(announcement_params)
        redirect_to olx_sale_announcement_path(@sale_announcement), notice: "Zapisano"
      else
        render :edit
      end
    end

    def destroy
      @sale_announcement.destroy

      redirect_to olx_sale_announcements_path, notice: "Usunięto ogłoszenie"
    end

    private

    def require_login
      redirect_to root_path, notice: "Zaloguj się" unless user_signed_in?
    end

    def set_sale_announcement
      @sale_announcement = Olx::SaleAnnouncementRecord.find(params[:id])
    end

    # Active announcements for everybody, plus the signed-in user's own archived ones.
    def visible_announcements
      scope = ::Olx::SaleAnnouncementRecord.includes(:user, :photos)
      @mine ? scope.where(user: current_user) : scope.visible_to(current_user)
    end

    def announcement_params
      params.require(:sale_announcement).permit(:name, :description, :archived, :price, photos_attributes: [:file, :_destroy, :id])
    end
  end
end
