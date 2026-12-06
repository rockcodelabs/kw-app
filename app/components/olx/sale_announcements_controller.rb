module Olx
  class SaleAnnouncementsController < ApplicationController
    append_view_path 'app/components'

    PER_PAGE = 24

    before_action :require_login, only: %i[new create edit update destroy renew]
    before_action :set_sale_announcement, only: %i[show edit update destroy renew]
    before_action -> { authorize! :update, @sale_announcement }, only: %i[edit update renew]
    before_action -> { authorize! :destroy, @sale_announcement }, only: :destroy

    def index
      @query = params[:q].to_s.strip
      @sort = ::Olx::SaleAnnouncementRecord::SORTS.key?(params[:sort]) ? params[:sort] : 'newest'
      @mine = user_signed_in? && params[:mine].present?
      @tab = params[:tab] == 'archive' ? 'archive' : 'current'

      filtered = filtered_announcements
      @counts = { 'current' => filtered.current.count, 'archive' => filtered.outdated.count }
      scope = @tab == 'archive' ? filtered.outdated : filtered.current
      @sale_announcements = scope.sorted_by(@sort).page(params[:page]).per(PER_PAGE)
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

    def renew
      @sale_announcement.renew!

      redirect_to olx_sale_announcement_path(@sale_announcement),
                  notice: "Ogłoszenie jest ważne do #{@sale_announcement.expires_at.to_date.strftime('%d.%m.%Y')}"
    end

    private

    def require_login
      redirect_to root_path, notice: "Zaloguj się" unless user_signed_in?
    end

    def set_sale_announcement
      @sale_announcement = Olx::SaleAnnouncementRecord.find(params[:id])
    end

    # Everything the search box and "only mine" narrow down; the tab (current / archive) is applied on top.
    def filtered_announcements
      scope = ::Olx::SaleAnnouncementRecord.includes(:user, :photos)
      scope = scope.where(user: current_user) if @mine
      scope.matching(@query)
    end

    def announcement_params
      params.require(:sale_announcement).permit(:name, :description, :archived, :price, photos_attributes: [:file, :_destroy, :id])
    end
  end
end
