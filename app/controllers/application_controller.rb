class ApplicationController < ActionController::API
  rescue_from ActiveRecord::RecordNotFound do
    render json: { error: "not_found" }, status: :not_found
  end

  private

  def require_user_id
    render json: { error: "x_user_id_required" }, status: :unauthorized if current_user_id.blank?
  end

  # ohaはリクエストごとにヘッダを変えられないため、負荷試験ではURLリストの
  # クエリ ?user_id= でユーザーを分散させる。ヘッダがあればヘッダを優先する。
  def current_user_id
    request.headers["X-User-Id"].presence || request.query_parameters["user_id"]
  end
end
