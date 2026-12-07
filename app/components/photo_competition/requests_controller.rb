module PhotoCompetition
  class RequestsController < ApplicationController
    append_view_path 'app/components'

    def new
      return redirect_to root_url, alert: 'Musisz być zalogowany!' unless user_signed_in?

      @edition = PhotoCompetition::EditionRecord.find_by(code: params[:edition_id])
      @request = @edition.photo_requests.new
    end

    def show
      @edition = PhotoCompetition::EditionRecord.find_by(code: params[:edition_id])
      @request = PhotoCompetition::RequestRecord.find(params[:id])
    end

    def create
      return redirect_to root_url, alert: 'Musisz być zalogowany!' unless user_signed_in?

      @edition = PhotoCompetition::EditionRecord.find_by(code: params[:edition_id])

      @request = @edition.photo_requests.new(request_params)
      @request.original_filename = request_params[:file]&.original_filename
      @request.user_id = current_user.id

      if @request.save
        redirect_to new_edition_request_path(edition_id: @edition.code), notice: "Zdjęcie zostało zgłoszone do konkursu w kategorii #{@request.category.name}!"
      else
        render :new
      end
    end

    def edit
      return redirect_to root_url, alert: 'Musisz być zalogowany!' unless user_signed_in?

      load_own_request
      return redirect_to_not_editable unless @request.editable_by?(current_user)
    end

    def update
      return redirect_to root_url, alert: 'Musisz być zalogowany!' unless user_signed_in?

      load_own_request
      return redirect_to_not_editable unless @request.editable_by?(current_user)

      if @request.update(category_params)
        redirect_to new_edition_request_path(edition_id: @edition.code), notice: "Kategoria zdjęcia została zmieniona na #{@request.category.name}!"
      else
        render :edit
      end
    end

    def accept
      return redirect_to root_url, alert: 'Musisz być zalogowany i mieć dostęp do zdjęć!' unless user_signed_in? && current_user.roles.include?('photo_competition')

      @request = PhotoCompetition::RequestRecord.find(params[:id])

      if @request.accepted?
        @request.update(accepted: false)

        redirect_to "/admin/editions/#{@request.edition.id}", notice: 'Zdjęcie zostało odakceptowane!'
      else
        @request.update(accepted: true)

        redirect_to "/admin/editions/#{@request.edition.id}?accepted=false", notice: 'Zdjęcie zostało zaakceptowane!'
      end
    end

    private

    def load_own_request
      @edition = PhotoCompetition::EditionRecord.find_by!(code: params[:edition_id])
      @request = current_user.photo_requests.where(edition_record_id: @edition.id).find(params[:id])
    end

    def redirect_to_not_editable
      redirect_to new_edition_request_path(edition_id: @edition.code),
                  alert: 'Tego zdjęcia nie można już edytować (zostało zaakceptowane lub zgłoszenia są zamknięte).'
    end

    def category_params
      params.require(:request).permit(:category_record_id)
    end

    def request_params
      params.require(:request).permit(:description, :file, :category_record_id, :file_cache, :title, :area)
    end
  end
end
